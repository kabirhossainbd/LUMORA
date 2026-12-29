import CoreVideo
import Flutter
import Foundation
import Metal

/// Everything the user can switch on for the picture. Shared by the engine and every renderer,
/// so switching cameras keeps the settings.
final class CameraEffects {
  struct Values {
    // Part of the picture: visible in the preview, in videos and in photos.
    var lut: MTLTexture?
    var lutIntensity: Float = 0
    var beauty: Float = 0
    var portraitBlur = false
    /// Subject position in the preview, from the top left.
    var focus = SIMD2<Float>(0.5, 0.5)
    /// Width / height to frame, or 0 for the full picture.
    var frameAspect: Float = 0

    // Shooting aids: only ever visible in the preview.
    var focusPeaking = false
    var zebras = false
    var falseColor = false
    var histogram = false

    var changesPicture: Bool {
      (lut != nil && lutIntensity > 0.001) || beauty > 0.01 || portraitBlur || frameAspect > 0.05
    }
    var hasOverlays: Bool { focusPeaking || zebras || falseColor }
  }

  private let lock = NSLock()
  private var values = Values()

  var current: Values {
    lock.lock()
    defer { lock.unlock() }
    return values
  }

  func update(_ change: (inout Values) -> Void) {
    lock.lock()
    defer { lock.unlock() }
    change(&values)
  }

  func setLut(cubeText: String?, intensity: Float) {
    guard let cubeText = cubeText,
          let device = MTLCreateSystemDefaultDevice(),
          let parsed = LumoraEngineBridge.parseCubeLutRgba8(cubeText),
          let size = parsed["size"] as? Int,
          let data = parsed["data"] as? Data else {
      update { $0.lutIntensity = 0 }
      return
    }
    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba8Unorm
    desc.width = size
    desc.height = size
    desc.depth = size
    desc.usage = [.shaderRead]
    guard let texture = device.makeTexture(descriptor: desc) else { return }
    data.withUnsafeBytes { ptr in
      if let base = ptr.baseAddress {
        texture.replace(
          region: MTLRegionMake3D(0, 0, 0, size, size, size), mipmapLevel: 0, slice: 0,
          withBytes: base, bytesPerRow: size * 4, bytesPerImage: size * size * 4
        )
      }
    }
    update {
      $0.lut = texture
      $0.lutIntensity = max(0, min(1, intensity))
    }
  }
}

/// Draws the camera effects with Metal and hands the result to Flutter without copying.
final class MetalPreviewRenderer: NSObject, FlutterTexture {
  private struct Uniforms {
    var focus: SIMD2<Float>
    var texel: SIMD2<Float>
    var screenScale: SIMD2<Float>
    var lutIntensity: Float
    var beauty: Float
    var portraitBlur: Float
    var frameAspect: Float
    var outputAspect: Float
    var focusPeaking: Float
    var zebras: Float
    var falseColor: Float
  }

  /// Frame size the effect strengths are tuned for. Other sizes scale with it, so a 4K video
  /// or a photo looks like the preview.
  private static let referenceSize = SIMD2<Float>(1080, 1920)

  let effects: CameraEffects
  var onHistogram: (([Double]) -> Void)?

  private let device: MTLDevice?
  private let commandQueue: MTLCommandQueue?
  private var textureCache: CVMetalTextureCache?
  private var pipeline: MTLComputePipelineState?
  private var emptyLut: MTLTexture?
  private var outputPool: CVPixelBufferPool?
  private var poolSize = (width: 0, height: 0)
  private var lastHistogram = 0.0

  private let lock = NSLock()
  private var previewBuffer: CVPixelBuffer?

  init(effects: CameraEffects) {
    self.effects = effects
    device = MTLCreateSystemDefaultDevice()
    commandQueue = device?.makeCommandQueue()
    super.init()
    guard let device = device else { return }
    CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
    let desc = MTLTextureDescriptor()
    desc.textureType = .type3D
    desc.pixelFormat = .rgba8Unorm
    emptyLut = device.makeTexture(descriptor: desc)
    do {
      let library = try device.makeLibrary(source: Self.shader, options: nil)
      if let function = library.makeFunction(name: "lumoraEffects") {
        pipeline = try device.makeComputePipelineState(function: function)
      }
    } catch {
      NSLog("LUMORA effects are unavailable: \(error)")
    }
  }

  /// Updates the preview and returns the picture to record: with the look, without overlays.
  func process(_ input: CVPixelBuffer, recording: Bool) -> CVPixelBuffer {
    let values = effects.current
    var picture = input
    var preview = input
    var jobs: [(target: CVPixelBuffer, overlays: Bool)] = []
    if values.changesPicture, recording || !values.hasOverlays, let buffer = makeOutput(like: input) {
      picture = buffer
      preview = buffer
      jobs.append((buffer, false))
    }
    if values.hasOverlays, let buffer = makeOutput(like: input) {
      preview = buffer
      jobs.append((buffer, true))
    }
    if !jobs.isEmpty, !render(input, to: jobs, values: values, screenScale: [1, 1]) {
      picture = input
      preview = input
    }
    lock.lock()
    previewBuffer = preview
    lock.unlock()
    if values.histogram { reportHistogram(picture) }
    return picture
  }

  /// Applies skin smoothing and portrait blur to a full-size photo. `screenScale` maps photo
  /// positions onto the preview, which shows only the middle of a wider photo.
  func processPhoto(
    _ input: CVPixelBuffer, values: CameraEffects.Values, screenScale: SIMD2<Float>
  ) -> CVPixelBuffer? {
    guard let output = Self.makePool(
      width: CVPixelBufferGetWidth(input), height: CVPixelBufferGetHeight(input)
    ).flatMap(Self.makeBuffer) else { return nil }
    return render(input, to: [(output, false)], values: values, screenScale: screenScale)
      ? output : nil
  }

  private func render(
    _ input: CVPixelBuffer, to jobs: [(target: CVPixelBuffer, overlays: Bool)],
    values: CameraEffects.Values, screenScale: SIMD2<Float>
  ) -> Bool {
    guard let pipeline = pipeline, let commands = commandQueue?.makeCommandBuffer(),
          let source = texture(of: input) else { return false }
    let width = CVPixelBufferGetWidth(input)
    let height = CVPixelBufferGetHeight(input)
    // Keeps the Core Video wrappers alive until the GPU is done.
    var retained = [source]
    for job in jobs {
      guard let target = texture(of: job.target),
            let encoder = commands.makeComputeCommandEncoder() else { return false }
      retained.append(target)
      var uniforms = Uniforms(
        focus: values.focus,
        texel: 1 / (Self.referenceSize * screenScale),
        screenScale: screenScale,
        lutIntensity: values.lut == nil ? 0 : values.lutIntensity,
        beauty: values.beauty,
        portraitBlur: values.portraitBlur ? 1 : 0,
        frameAspect: values.frameAspect,
        outputAspect: Float(width) / Float(height),
        focusPeaking: job.overlays && values.focusPeaking ? 1 : 0,
        zebras: job.overlays && values.zebras ? 1 : 0,
        falseColor: job.overlays && values.falseColor ? 1 : 0
      )
      encoder.setComputePipelineState(pipeline)
      encoder.setTexture(CVMetalTextureGetTexture(source), index: 0)
      encoder.setTexture(CVMetalTextureGetTexture(target), index: 1)
      encoder.setTexture(values.lut ?? emptyLut, index: 2)
      encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
      // Whole groups work on every GPU; the shader skips pixels outside the picture.
      let groupW = pipeline.threadExecutionWidth
      let groupH = max(1, pipeline.maxTotalThreadsPerThreadgroup / groupW)
      encoder.dispatchThreadgroups(
        MTLSize(
          width: (width + groupW - 1) / groupW, height: (height + groupH - 1) / groupH, depth: 1
        ),
        threadsPerThreadgroup: MTLSize(width: groupW, height: groupH, depth: 1)
      )
      encoder.endEncoding()
    }
    commands.commit()
    commands.waitUntilCompleted()
    return withExtendedLifetime(retained) { commands.status == .completed }
  }

  private func texture(of buffer: CVPixelBuffer) -> CVMetalTexture? {
    guard let cache = textureCache else { return nil }
    var texture: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm,
      CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &texture
    )
    return texture
  }

  private func makeOutput(like input: CVPixelBuffer) -> CVPixelBuffer? {
    let size = (width: CVPixelBufferGetWidth(input), height: CVPixelBufferGetHeight(input))
    if outputPool == nil || poolSize != size {
      outputPool = Self.makePool(width: size.width, height: size.height)
      poolSize = size
    }
    return outputPool.flatMap(Self.makeBuffer)
  }

  static func makePool(width: Int, height: Int) -> CVPixelBufferPool? {
    var pool: CVPixelBufferPool?
    CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
      kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ] as CFDictionary, &pool)
    return pool
  }

  static func makeBuffer(_ pool: CVPixelBufferPool) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
    return buffer
  }

  private func reportHistogram(_ buffer: CVPixelBuffer) {
    guard let onHistogram = onHistogram else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard now - lastHistogram >= 0.22 else { return }
    lastHistogram = now
    onHistogram(Self.histogram(buffer))
  }

  /// Brightness distribution over the whole picture, in 32 bins scaled to a peak of 1.
  static func histogram(_ buffer: CVPixelBuffer) -> [Double] {
    var bins = [Double](repeating: 0, count: 32)
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return bins }
    let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
    let grid = 64
    for gy in 0..<grid {
      let row = base + (height * (2 * gy + 1) / (2 * grid)) * rowBytes
      for gx in 0..<grid {
        let pixel = (row + (width * (2 * gx + 1) / (2 * grid)) * 4)
          .assumingMemoryBound(to: UInt8.self)
        let luma = 0.0722 * Double(pixel[0]) + 0.7152 * Double(pixel[1])
          + 0.2126 * Double(pixel[2])
        bins[min(31, Int(luma / 8))] += 1
      }
    }
    let peak = max(1, bins.max() ?? 1)
    return bins.map { $0 / peak }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return previewBuffer.map { Unmanaged.passRetained($0) }
  }

  /// Follows the fragment shader in GlPreviewRenderer.kt so both platforms look alike.
  private static let shader = """
  #include <metal_stdlib>
  using namespace metal;

  struct Uniforms {
    float2 focus;
    float2 texel;
    float2 screenScale;
    float lutIntensity;
    float beauty;
    float portraitBlur;
    float frameAspect;
    float outputAspect;
    float focusPeaking;
    float zebras;
    float falseColor;
  };

  constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);

  static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

  static float3 pick(texture2d<float, access::sample> tex, float2 uv) {
    return tex.sample(smooth, uv).rgb;
  }

  kernel void lumoraEffects(
      texture2d<float, access::sample> inTex [[texture(0)]],
      texture2d<float, access::write> outTex [[texture(1)]],
      texture3d<float, access::sample> lutTex [[texture(2)]],
      constant Uniforms &u [[buffer(0)]],
      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(outTex.get_width(), outTex.get_height());
    float2 screen = (uv - 0.5) * u.screenScale + 0.5;

    if (u.frameAspect > 0.05) {
      float2 visible = u.frameAspect > u.outputAspect
          ? float2(1.0, u.outputAspect / u.frameAspect)
          : float2(u.frameAspect / u.outputAspect, 1.0);
      if (any(abs(uv - 0.5) > visible * 0.5)) {
        outTex.write(float4(0.0, 0.0, 0.0, 1.0), gid);
        return;
      }
    }

    float3 color = pick(inTex, uv);

    if (u.portraitBlur > 0.5) {
      float amount = smoothstep(0.18, 0.48, distance(screen, u.focus));
      if (amount > 0.01) {
        // An even spiral of samples gives a round, soft blur without visible copies.
        float3 sum = color;
        for (int i = 1; i <= 24; i++) {
          float angle = float(i) * 2.39996;
          float radius = 12.0 * amount * sqrt(float(i) / 24.0);
          sum += pick(inTex, uv + float2(cos(angle), sin(angle)) * radius * u.texel);
        }
        color = sum / 25.0;
      }
    }

    if (u.beauty > 0.01) {
      float2 d = u.texel * 2.2;
      float3 s0 = pick(inTex, uv + float2(d.x, 0.0));
      float3 s1 = pick(inTex, uv - float2(d.x, 0.0));
      float3 s2 = pick(inTex, uv + float2(0.0, d.y));
      float3 s3 = pick(inTex, uv - float2(0.0, d.y));
      float center = luma(color);
      float w0 = exp(-abs(luma(s0) - center) * 18.0);
      float w1 = exp(-abs(luma(s1) - center) * 18.0);
      float w2 = exp(-abs(luma(s2) - center) * 18.0);
      float w3 = exp(-abs(luma(s3) - center) * 18.0);
      float3 soft = (color + s0 * w0 + s1 * w1 + s2 * w2 + s3 * w3) / (1.0 + w0 + w1 + w2 + w3);
      float skin = smoothstep(0.01, 0.14, color.r - color.b) * smoothstep(0.15, 0.45, center);
      color = mix(color, soft + 0.03 * u.beauty, u.beauty * (0.35 + 0.65 * skin));
    }

    if (u.lutIntensity > 0.001) {
      // The table's first and last entries sit half a texel in from the edges.
      float lutSize = float(lutTex.get_width());
      float3 at = (clamp(color, 0.0, 1.0) * (lutSize - 1.0) + 0.5) / lutSize;
      float3 graded = lutTex.sample(smooth, at).rgb;
      color = mix(color, graded, u.lutIntensity);
    }

    if (u.focusPeaking > 0.5) {
      float2 dx = float2(u.texel.x, 0.0);
      float2 dy = float2(0.0, u.texel.y);
      float edge = abs(luma(pick(inTex, uv + dx)) - luma(pick(inTex, uv - dx)))
          + abs(luma(pick(inTex, uv + dy)) - luma(pick(inTex, uv - dy)));
      if (edge > 0.20) {
        color = mix(color, float3(0.84, 0.72, 0.47), clamp((edge - 0.20) * 3.0, 0.35, 0.95));
      }
    }
    if (u.falseColor > 0.5) {
      float l = luma(color);
      if (l < 0.05) color = float3(0.32, 0.14, 0.68);
      else if (l < 0.20) color = float3(0.10, 0.62, 0.88);
      else if (l >= 0.40 && l <= 0.58) color = float3(0.16, 0.78, 0.42);
      else if (l > 0.78 && l <= 0.94) color = float3(0.95, 0.80, 0.22);
      else if (l > 0.94) color = float3(0.96, 0.22, 0.22);
      else color = float3(l);
    }
    if (u.zebras > 0.5 && luma(color) > 0.94) {
      float2 reference = screen / u.texel;
      float stripe = step(0.5, fract((reference.x + reference.y) * 0.06));
      color = mix(color, float3(1.0, 0.32, 0.32), stripe * 0.65);
    }
    outTex.write(float4(color, 1.0), gid);
  }
  """
}
