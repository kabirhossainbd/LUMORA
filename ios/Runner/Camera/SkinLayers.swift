import Metal
import simd

/// Splits the picture into layers, so skin can be treated like a retoucher would: tone apart from
/// texture. The color of the result is the soft tone under the texture; its alpha says how much
/// detail there is, from flat skin (0) to lashes, hair and outlines (1). Its smaller copies
/// (mipmaps) hold the tone of ever wider areas. Twin of SkinLayers.kt.
final class SkinLayers {
  private struct Step {
    var offset: SIMD2<Float>
    var pack: Float
    var unused: Float = 0
  }

  private let device: MTLDevice
  private let shrink: MTLComputePipelineState
  private let blur: MTLComputePipelineState
  private let detail: MTLComputePipelineState
  private var textures: [MTLTexture] = []

  init?(device: MTLDevice, library: MTLLibrary) {
    func pipeline(_ name: String) -> MTLComputePipelineState? {
      library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
    }
    guard let shrink = pipeline("skinShrink"), let blur = pipeline("skinBlur"),
          let detail = pipeline("skinDetail") else { return nil }
    self.device = device
    self.shrink = shrink
    self.blur = blur
    self.detail = detail
  }

  /// Adds the work to `commands`; the result is ready for whatever is encoded after it.
  func encode(
    _ source: MTLTexture, width: Int, height: Int, to commands: MTLCommandBuffer
  ) -> MTLTexture? {
    if textures.first?.width != width || textures.first?.height != height {
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true
      )
      desc.usage = [.shaderRead, .shaderWrite]
      desc.storageMode = .private
      textures = (0..<3).compactMap { _ in device.makeTexture(descriptor: desc) }
    }
    guard textures.count == 3, let encoder = commands.makeComputeCommandEncoder() else { return nil }
    let (a, b, c) = (textures[0], textures[1], textures[2])
    let x = SIMD2<Float>(1 / Float(width), 0)
    let y = SIMD2<Float>(0, 1 / Float(height))
    func run(_ pipeline: MTLComputePipelineState, _ from: MTLTexture, _ soft: MTLTexture, _ to: MTLTexture, _ offset: SIMD2<Float> = .zero, pack: Bool = false) {
      var step = Step(offset: offset, pack: pack ? 1 : 0)
      encoder.setComputePipelineState(pipeline)
      encoder.setTexture(from, index: 0)
      encoder.setTexture(soft, index: 1)
      encoder.setTexture(to, index: 2)
      encoder.setBytes(&step, length: MemoryLayout<Step>.stride, index: 0)
      let groupW = pipeline.threadExecutionWidth
      let groupH = max(1, pipeline.maxTotalThreadsPerThreadgroup / groupW)
      encoder.dispatchThreadgroups(
        MTLSize(width: (width + groupW - 1) / groupW, height: (height + groupH - 1) / groupH, depth: 1),
        threadsPerThreadgroup: MTLSize(width: groupW, height: groupH, depth: 1)
      )
    }
    run(shrink, source, source, a)
    run(blur, a, a, b, x)
    run(blur, b, b, c, y)
    run(detail, a, c, b)
    run(blur, b, b, a, x)
    run(blur, a, c, b, y, pack: true)
    encoder.endEncoding()
    guard let copies = commands.makeBlitCommandEncoder() else { return nil }
    copies.generateMipmaps(for: b)
    copies.endEncoding()
    return b
  }

  static let shader = """

  struct SkinStep { float2 offset; float pack; float unused; };

  static float2 skinPlace(uint2 gid, texture2d<float, access::write> to) {
    return (float2(gid) + 0.5) / float2(to.get_width(), to.get_height());
  }

  kernel void skinShrink(
      texture2d<float, access::sample> from [[texture(0)]],
      texture2d<float, access::write> to [[texture(2)]],
      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= to.get_width() || gid.y >= to.get_height()) return;
    float3 sum = float3(0.0);
    for (int y = 0; y < 4; y++) {
      for (int x = 0; x < 4; x++) {
        float2 at = (float2(gid) + (float2(x, y) + 0.5) / 4.0) / float2(to.get_width(), to.get_height());
        sum += from.sample(smooth, at).rgb;
      }
    }
    to.write(float4(sum / 16.0, 1.0), gid);
  }

  // A soft bell curve, about four small pixels wide.
  kernel void skinBlur(
      texture2d<float, access::sample> from [[texture(0)]],
      texture2d<float, access::sample> soft [[texture(1)]],
      texture2d<float, access::write> to [[texture(2)]],
      constant SkinStep &step [[buffer(0)]],
      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= to.get_width() || gid.y >= to.get_height()) return;
    float2 at = skinPlace(gid, to);
    const float far[4] = {1.476, 3.445, 5.415, 7.386};
    const float weight[4] = {0.1982, 0.1470, 0.0757, 0.0251};
    float3 sum = from.sample(smooth, at).rgb * 0.1080;
    for (int i = 0; i < 4; i++) {
      sum += (from.sample(smooth, at - step.offset * far[i]).rgb
          + from.sample(smooth, at + step.offset * far[i]).rgb) * weight[i];
    }
    to.write(step.pack > 0.5 ? float4(soft.sample(smooth, at).rgb, sum.r) : float4(sum, 1.0), gid);
  }

  kernel void skinDetail(
      texture2d<float, access::sample> from [[texture(0)]],
      texture2d<float, access::sample> soft [[texture(1)]],
      texture2d<float, access::write> to [[texture(2)]],
      uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= to.get_width() || gid.y >= to.get_height()) return;
    float2 at = skinPlace(gid, to);
    float3 d = from.sample(smooth, at).rgb - soft.sample(smooth, at).rgb;
    to.write(float4(float3(min(length(d) * 2.5, 1.0)), 1.0), gid);
  }
  """
}
