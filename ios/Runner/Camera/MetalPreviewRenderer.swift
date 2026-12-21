import CoreVideo
import Flutter
import Foundation
import Metal

/// Zero-copy Metal preview renderer implementing FlutterTexture.
/// Processes camera CVPixelBuffers on the GPU with optional 3D LUT grading
/// and exposes an IOSurface-backed CVPixelBuffer directly to Flutter.
final class MetalPreviewRenderer: NSObject, FlutterTexture {
  private let device: MTLDevice?
  private let commandQueue: MTLCommandQueue?
  private var textureCache: CVMetalTextureCache?
  private var computePipeline: MTLComputePipelineState?
  private var lutTexture: MTLTexture?
  private var lutIntensity: Float = 0.0
  private var focusPeakingEnabled = false
  private var zebrasEnabled = false
  private var falseColorEnabled = false
  private var histogramEnabled = false
  private var portraitBokehEnabled = false
  private var frameAspect: Float = 0.0

  private let lock = NSLock()
  private var latestOutputBuffer: CVPixelBuffer?
  private var outputPool: CVPixelBufferPool?
  private var poolWidth = 0
  private var poolHeight = 0

  override init() {
    self.device = MTLCreateSystemDefaultDevice()
    self.commandQueue = device?.makeCommandQueue()
    super.init()

    if let device = device {
      CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
      setupComputePipeline(device: device)
    }
  }

  private func setupComputePipeline(device: MTLDevice) {
    let msl = """
    #include <metal_stdlib>
    using namespace metal;

    kernel void lumoraLutKernel(
        texture2d<float, access::read> inTex [[texture(0)]],
        texture2d<float, access::write> outTex [[texture(1)]],
        texture3d<float, access::sample> lutTex [[texture(2)]],
        constant float &lutIntensity [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]) {
      if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) {
        return;
      }
      float4 base = inTex.read(gid);
      if (lutIntensity > 0.001f) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float3 graded = lutTex.sample(s, clamp(base.rgb, 0.0f, 1.0f)).rgb;
        outTex.write(float4(mix(base.rgb, graded, lutIntensity), base.a), gid);
      } else {
        outTex.write(base, gid);
      }
    }
    """
    guard let library = try? device.makeLibrary(source: msl, options: nil),
          let fn = library.makeFunction(name: "lumoraLutKernel") else {
      return
    }
    computePipeline = try? device.makeComputePipelineState(function: fn)
  }

  func updateLut(cubeText: String?, intensity: Float) {
    lock.lock()
    defer { lock.unlock() }

    guard let cubeText = cubeText,
          let device = device,
          let parsed = LumoraEngineBridge.parseCubeLutRgba8(cubeText),
          let size = parsed["size"] as? Int,
          let data = parsed["data"] as? Data else {
      lutIntensity = 0.0
      return
    }

    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba8Unorm
    desc.width = size
    desc.height = size
    desc.depth = size
    desc.usage = [.shaderRead]

    guard let tex = device.makeTexture(descriptor: desc) else { return }
    data.withUnsafeBytes { ptr in
      if let base = ptr.baseAddress {
        tex.replace(
          region: MTLRegionMake3D(0, 0, 0, size, size, size),
          mipmapLevel: 0,
          slice: 0,
          withBytes: base,
          bytesPerRow: size * 4,
          bytesPerImage: size * size * 4
        )
      }
    }
    lutTexture = tex
    lutIntensity = max(0.0, min(1.0, intensity))
  }

  func processSampleBuffer(_ inputBuffer: CVPixelBuffer) -> Bool {
    let width = CVPixelBufferGetWidth(inputBuffer)
    let height = CVPixelBufferGetHeight(inputBuffer)

    lock.lock()
    let intensity = lutIntensity
    let activeLut = lutTexture
    lock.unlock()

    // Fast path when no LUT is active and no GPU pass is required: retain input directly.
    if intensity <= 0.001 || activeLut == nil || computePipeline == nil || textureCache == nil {
      lock.lock()
      latestOutputBuffer = inputBuffer
      lock.unlock()
      return true
    }

    guard let cache = textureCache,
          let queue = commandQueue,
          let pipeline = computePipeline,
          let lut = activeLut,
          let outBuffer = acquireOutputBuffer(width: width, height: height) else {
      return false
    }

    var inCvTex: CVMetalTexture?
    var outCvTex: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, cache, inputBuffer, nil, .bgra8Unorm, width, height, 0, &inCvTex
    )
    CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, cache, outBuffer, nil, .bgra8Unorm, width, height, 0, &outCvTex
    )

    guard let inTex = inCvTex.flatMap({ CVMetalTextureGetTexture($0) }),
          let outTex = outCvTex.flatMap({ CVMetalTextureGetTexture($0) }),
          let cmdBuf = queue.makeCommandBuffer(),
          let encoder = cmdBuf.makeComputeCommandEncoder() else {
      return false
    }

    var intensityVar = intensity
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(inTex, index: 0)
    encoder.setTexture(outTex, index: 1)
    encoder.setTexture(lut, index: 2)
    encoder.setBytes(&intensityVar, length: MemoryLayout<Float>.size, index: 0)

    let tgWidth = pipeline.threadExecutionWidth
    let tgHeight = max(1, pipeline.maxTotalThreadsPerThreadgroup / tgWidth)
    let threadgroupSize = MTLSize(width: tgWidth, height: tgHeight, depth: 1)
    let gridSize = MTLSize(width: width, height: height, depth: 1)
    encoder.dispatchThreads(gridSize, threadsPerThreadgroup: threadgroupSize)
    encoder.endEncoding()

    cmdBuf.commit()
    cmdBuf.waitUntilCompleted()

    lock.lock()
    latestOutputBuffer = outBuffer
    lock.unlock()
    return true
  }

  private func acquireOutputBuffer(width: Int, height: Int) -> CVPixelBuffer? {
    if outputPool == nil || poolWidth != width || poolHeight != height {
      let attrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        kCVPixelBufferMetalCompatibilityKey as String: true,
      ]
      var pool: CVPixelBufferPool?
      CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &pool)
      outputPool = pool
      poolWidth = width
      poolHeight = height
    }
    var outBuffer: CVPixelBuffer?
    if let pool = outputPool {
      CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer)
    }
    return outBuffer
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let buf = latestOutputBuffer else { return nil }
    return Unmanaged.passRetained(buf)
  }

  func latestProcessedPixelBuffer() -> CVPixelBuffer? {
    lock.lock()
    defer { lock.unlock() }
    return latestOutputBuffer
  }

  func setAssists(focusPeaking: Bool, zebras: Bool, falseColor: Bool, histogram: Bool) {
    lock.lock()
    focusPeakingEnabled = focusPeaking
    zebrasEnabled = zebras
    falseColorEnabled = falseColor
    histogramEnabled = histogram
    lock.unlock()
  }

  func setPortraitBokeh(_ enabled: Bool) {
    lock.lock()
    portraitBokehEnabled = enabled
    lock.unlock()
  }

  func setFrameAspect(_ aspect: Float) {
    lock.lock()
    frameAspect = aspect
    lock.unlock()
  }
}
