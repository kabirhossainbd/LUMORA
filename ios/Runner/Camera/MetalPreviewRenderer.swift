import CoreVideo
import Flutter
import Foundation
import ImageIO
import Metal

/// Everything the user can switch on for the picture. Shared by the engine and every renderer,
/// so switching cameras keeps the settings.
final class CameraEffects {
  struct Values {
    // Part of the picture: visible in the preview, in videos and in photos.
    var lut: MTLTexture?
    var lutIntensity: Float = 0
    var beauty = BeautySettings()
    /// A see-through picture laid over the framed area.
    var frame: MTLTexture?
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
      (lut != nil && lutIntensity > 0.001) || beauty.isOn || portraitBlur
        || frameAspect > 0.05 || frame != nil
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

  func setFrame(png: Data?) {
    var texture: MTLTexture?
    if let png = png, let device = MTLCreateSystemDefaultDevice(),
       let source = CGImageSourceCreateWithData(png as CFData, nil),
       let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
       let context = CGContext(
         data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
         bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
       ), let pixels = context.data {
      let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      context.clear(size)
      context.draw(image, in: size)
      texture = device.makeTexture(descriptor: .texture2DDescriptor(
        pixelFormat: .rgba8Unorm, width: image.width, height: image.height, mipmapped: false
      ))
      texture?.replace(
        region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0,
        withBytes: pixels, bytesPerRow: image.width * 4
      )
    }
    update { $0.frame = texture }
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
    var shapeA: SIMD4<Float>
    var lipstick: SIMD4<Float>
    var blush: SIMD4<Float>
    var shadow: SIMD4<Float>
    var lines: SIMD4<Float>
    var skin: SIMD4<Float>
    var detail: SIMD4<Float>
    var care: SIMD4<Float>
    var focus: SIMD2<Float>
    var texel: SIMD2<Float>
    var screenScale: SIMD2<Float>
    var shapeB: SIMD2<Float>
    var lutIntensity: Float
    var portraitBlur: Float
    var frameAspect: Float
    var outputAspect: Float
    var focusPeaking: Float
    var zebras: Float
    var falseColor: Float
    var faceCount: Float
    var makeup: Float
    var frameOn: Float
    var layers: Float
  }

  /// Frame size the effect strengths are tuned for. Other sizes scale with it, so a 4K video
  /// or a photo looks like the preview.
  private static let referenceSize = SIMD2<Float>(1080, 1920)

  let effects: CameraEffects
  var onHistogram: (([Double]) -> Void)?
  var onFaceVisible: ((Bool) -> Void)?
  private let tracker: FaceTracker
  private let follower: FaceFollower
  private var faceVisible = false

  private let device: MTLDevice?
  private let commandQueue: MTLCommandQueue?
  private var textureCache: CVMetalTextureCache?
  private var pipeline: MTLComputePipelineState?
  private var skinLayers: SkinLayers?
  private var emptyLut: MTLTexture?
  private var emptyPicture: MTLTexture?
  private var outputPool: CVPixelBufferPool?
  private var poolSize = (width: 0, height: 0)
  private var lastHistogram = 0.0

  private let lock = NSLock()
  private var previewBuffer: CVPixelBuffer?

  init(effects: CameraEffects, tracker: FaceTracker = FaceTracker()) {
    self.tracker = tracker
    follower = FaceFollower(tracker)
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
    emptyPicture = device.makeTexture(descriptor: .texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
    ))
    do {
      let library = try device.makeLibrary(source: Self.shader + SkinLayers.shader, options: nil)
      skinLayers = SkinLayers(device: device, library: library)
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
    let faces = followFaces(input, values: values)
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
    if !jobs.isEmpty, !render(input, to: jobs, values: values, faces: faces, screenScale: [1, 1]) {
      picture = input
      preview = input
    }
    lock.lock()
    previewBuffer = preview
    lock.unlock()
    if values.histogram { reportHistogram(picture) }
    return picture
  }

  private func followFaces(_ input: CVPixelBuffer, values: CameraEffects.Values) -> FaceFrame {
    var faces = FaceFrame.none
    if values.beauty.needsFace {
      faces = follower.update(input)
    }
    if (faces.count > 0) != faceVisible {
      faceVisible = faces.count > 0
      if faceVisible || values.beauty.needsFace { onFaceVisible?(faceVisible) }
    }
    return faces
  }

  /// Applies the beauty tools and portrait blur to a full-size photo. `screenScale` maps photo
  /// positions onto the preview, which shows only the middle of a wider photo.
  func processPhoto(
    _ input: CVPixelBuffer, values: CameraEffects.Values, screenScale: SIMD2<Float>
  ) -> CVPixelBuffer? {
    guard let output = Self.makePool(
      width: CVPixelBufferGetWidth(input), height: CVPixelBufferGetHeight(input)
    ).flatMap(Self.makeBuffer) else { return nil }
    // Searched again, because the face may have moved since the last preview picture.
    let aspect = Float(CVPixelBufferGetWidth(input)) / Float(CVPixelBufferGetHeight(input))
    let faces = values.beauty.needsFace
      ? FaceFrame(tracker.find(input), aspect: aspect) : .none
    return render(input, to: [(output, false)], values: values, faces: faces, screenScale: screenScale)
      ? output : nil
  }

  private func render(
    _ input: CVPixelBuffer, to jobs: [(target: CVPixelBuffer, overlays: Bool)],
    values: CameraEffects.Values, faces: FaceFrame, screenScale: SIMD2<Float>
  ) -> Bool {
    guard let pipeline = pipeline, let commands = commandQueue?.makeCommandBuffer(),
          let source = texture(of: input) else { return false }
    let width = CVPixelBufferGetWidth(input)
    let height = CVPixelBufferGetHeight(input)
    // Keeps the Core Video wrappers alive until the GPU is done.
    var retained = [source]
    var soft: MTLTexture?
    if values.beauty.needsLayers, let picture = CVMetalTextureGetTexture(source) {
      // A quarter of the preview, whatever the size of the picture.
      let size = Self.referenceSize * screenScale / 4
      soft = skinLayers?.encode(picture, width: Int(size.x), height: Int(size.y), to: commands)
    }
    for job in jobs {
      guard let target = texture(of: job.target),
            let encoder = commands.makeComputeCommandEncoder() else { return false }
      retained.append(target)
      let b = values.beauty
      var uniforms = Uniforms(
        shapeA: SIMD4(b.slim, b.jaw, b.chin, b.eyes),
        lipstick: SIMD4(b.lipColor, b.lipstick),
        blush: SIMD4(b.blushColor, b.blush),
        shadow: SIMD4(b.shadowColor, b.shadow),
        lines: SIMD4(b.liner, b.brows, b.eyeLight, 0),
        skin: SIMD4(b.smooth, b.bright, b.rosy, b.brightAll ? 1 : 0),
        detail: SIMD4(b.acne, b.clarity, b.sharpen, 0),
        care: SIMD4(b.contour, b.teeth, b.darkCircles, b.wrinkles),
        focus: values.focus,
        texel: 1 / (Self.referenceSize * screenScale),
        screenScale: screenScale,
        shapeB: SIMD2(b.nose, b.lips),
        lutIntensity: values.lut == nil ? 0 : values.lutIntensity,
        portraitBlur: values.portraitBlur ? 1 : 0,
        frameAspect: values.frameAspect,
        outputAspect: Float(width) / Float(height),
        focusPeaking: job.overlays && values.focusPeaking ? 1 : 0,
        zebras: job.overlays && values.zebras ? 1 : 0,
        falseColor: job.overlays && values.falseColor ? 1 : 0,
        faceCount: Float(faces.count),
        makeup: faces.mask == nil ? 0 : 1,
        frameOn: values.frame == nil ? 0 : 1,
        layers: soft == nil ? 0 : 1
      )
      encoder.setComputePipelineState(pipeline)
      encoder.setTexture(CVMetalTextureGetTexture(source), index: 0)
      encoder.setTexture(CVMetalTextureGetTexture(target), index: 1)
      encoder.setTexture(values.lut ?? emptyLut, index: 2)
      encoder.setTexture(faces.mask ?? emptyPicture, index: 3)
      encoder.setTexture(values.frame ?? emptyPicture, index: 4)
      encoder.setTexture(soft ?? emptyPicture, index: 5)
      encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
      encoder.setBytes(
        faces.values, length: MemoryLayout<SIMD4<Float>>.stride * faces.values.count, index: 1
      )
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
    float4 shapeA;   // slim, jaw, chin, eyes
    float4 lipstick; // color, strength
    float4 blush;
    float4 shadow;
    float4 lines;    // liner, brows, eye light
    float4 skin;     // smooth, bright, rosy, brighten everything
    float4 detail;   // acne, clarity, sharpen
    float4 care;     // contour, teeth, dark circles, wrinkles
    float2 focus;
    float2 texel;
    float2 screenScale;
    float2 shapeB;   // nose, lips
    float lutIntensity;
    float portraitBlur;
    float frameAspect;
    float outputAspect;
    float focusPeaking;
    float zebras;
    float falseColor;
    float faceCount;
    float makeup;
    float frameOn;
    float layers;
  };

  constexpr sampler smooth(
      coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

  static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

  static float3 pick(texture2d<float, access::sample> tex, float2 uv) {
    return tex.sample(smooth, uv).rgb;
  }

  // A place in the picture, in the coordinates of a face: see FaceSpace.
  static float2 inFace(constant float4 *face, float aspect, int i, float2 at) {
    float2 d = (at - face[i * 5].xy) * float2(aspect, 1.0);
    return float2(dot(d, face[i * 5].zw), dot(d, face[i * 5 + 4].zw));
  }

  static float2 outOfFace(constant float4 *face, float aspect, int i, float2 p) {
    float4 base = face[i * 5];
    float2 down = face[i * 5 + 4].zw;
    float2 d = float2(p.x * down.y - p.y * base.w, p.y * base.z - p.x * down.x)
        / (base.z * down.y - base.w * down.x);
    return base.xy + d / float2(aspect, 1.0);
  }

  // Pulls a round area towards or away from its middle, fading out at the rim.
  static float2 pull(float2 p, float2 middle, float2 size, float2 amount) {
    float2 d = p - middle;
    float2 n = d / size;
    float inside = 1.0 - min(dot(n, n), 1.0);
    return p + d * amount * inside * inside;
  }

  // Where the reshaped picture takes its pixels from.
  static float2 reshape(constant Uniforms &u, constant float4 *face, float aspect, float2 at) {
    float2 start = at;
    for (int i = 0; i < int(u.faceCount); i++) {
      float2 p = inFace(face, aspect, i, at);
      float4 mouth = face[i * 5 + 3];
      float chin = mouth.w;
      if (abs(p.x) > 2.6 || p.y < -1.2 || p.y > chin + 0.8) continue;
      float4 eyes = face[i * 5 + 1];
      float4 nose = face[i * 5 + 2];
      float4 edge = face[i * 5 + 4];
      float side = p.x < 0.0 ? p.x / edge.x : p.x / edge.y;
      // Strongest inside the cheeks and fading evenly outside, so the face changes more than what
      // is behind it and straight lines there stay calm.
      float ring = 1.0 - min(side * side / 2.89, 1.0);
      float across = ring * ring * 2.1;
      float below = 1.0 - smoothstep(chin, chin + 0.7, p.y);
      float cheeks = smoothstep(-0.45, 0.75, p.y) * below;
      float jaw = smoothstep(chin * 0.1, chin, p.y) * below;
      float2 q = p;
      float narrow = 0.1 * u.shapeA.x * cheeks + 0.12 * u.shapeA.y * jaw;
      q.x *= 1.0 + narrow / (1.0 + 1.5 * narrow) * across;
      q.y += 0.1 * u.shapeA.z * smoothstep(chin * 0.5, chin, p.y) * below * min(across, 1.0);
      float2 eyeSize = float2(nose.w * 2.0);
      q = pull(q, eyes.xy, eyeSize, float2(-0.3 * u.shapeA.w));
      q = pull(q, eyes.zw, eyeSize, float2(-0.3 * u.shapeA.w));
      q = pull(q, nose.xy, float2(nose.z * 2.2, 0.45), float2(0.4 * u.shapeB.x, 0.0));
      q = pull(q, mouth.xy, float2(mouth.z * 1.5, mouth.z * 1.1), float2(-0.08, -0.3) * u.shapeB.y);
      at = outOfFace(face, aspect, i, q);
    }
    // Nothing is known beyond the picture, so its rim stays where it is.
    float2 rim = min(start, 1.0 - start);
    return mix(start, at, smoothstep(0.0, 0.08, min(rim.x, rim.y)));
  }

  // How much a color looks like skin, of any shade: judged by its hue, not by its brightness.
  static float skinness(float3 c) {
    float warm = (c.r - c.b) / max(c.r, 0.02);
    return smoothstep(0.06, 0.22, warm) * (1.0 - smoothstep(0.72, 0.9, warm))
        * smoothstep(0.1, 0.22, luma(c)) * smoothstep(-0.04, 0.02, c.r - c.g);
  }

  // The eyes, brows and lips of the faces, which smoothing must leave alone.
  static float features(
      constant Uniforms &u, constant float4 *face, float aspect, texture2d<float, access::sample> maskTex,
      float2 from) {
    float found = 0.0;
    for (int i = 0; i < int(u.faceCount); i++) {
      float2 at = (inFace(face, aspect, i, from) - float2(-1.4, -1.0)) / 2.8;
      if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) continue;
      at = float2((at.x + float(i)) * 0.5, at.y * 0.25);
      float3 lines = maskTex.sample(smooth, at + float2(0.0, 0.25)).rgb;
      // Twice, a little apart, to take the lashes above and below the eye in as well.
      float above = maskTex.sample(smooth, at + float2(0.0, 0.258)).b;
      float under = maskTex.sample(smooth, at + float2(0.0, 0.242)).b;
      float eye = max(lines.b, max(above, under));
      found = max(found, max(max(eye, lines.r), max(lines.g * 0.8, maskTex.sample(smooth, at).r * 0.7)));
    }
    return smoothstep(0.0, 0.6, found);
  }

  // Removes what the skin should not have: spots, dark circles, lines. Teeth and contour too.
  static float3 retouch(
      constant Uniforms &u, constant float4 *face, float aspect, texture2d<float, access::sample> maskTex,
      texture2d<float, access::sample> softTex, float3 color, float2 p, float2 from, float4 soft, int i) {
    float2 at = (p - float2(-1.4, -1.0)) / 2.8;
    if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) return color;
    at = float2((at.x + float(i)) * 0.5, at.y * 0.25);
    float3 zones = maskTex.sample(smooth, at + float2(0.0, 0.5)).rgb;
    float3 form = maskTex.sample(smooth, at + float2(0.0, 0.75)).rgb;
    if (u.layers > 0.5) {
      // Beards and brows are full of detail; spots and lines sit on otherwise calm skin.
      float calm = 1.0 - smoothstep(0.35, 0.65, soft.a);
      float3 wide = softTex.sample(smooth, from, level(2.2)).rgb;
      float darker = luma(wide) - luma(color);
      if (u.detail.x > 0.01) {
        float redder = (color.r - color.g) - (wide.r - wide.g);
        float spot = smoothstep(0.012, 0.05, max(darker, redder)) * (1.0 - smoothstep(0.25, 0.4, darker));
        color = mix(color, wide, spot * calm * form.b * u.detail.x * 0.9);
      }
      if (u.care.w > 0.01) {
        float line = max(luma(wide) - luma(color), 0.0);
        line *= 1.0 - smoothstep(0.18, 0.32, line);
        color += wide / max(luma(wide), 0.05) * line * zones.g * calm * u.care.w * 0.85;
      }
      if (u.care.z > 0.01) {
        // Lifts the skin under each eye to the tone of the cheek below it.
        float4 eyes = face[i * 5 + 1];
        float2 eye = p.x < (eyes.x + eyes.z) * 0.5 ? eyes.xy : eyes.zw;
        float3 cheek = softTex.sample(smooth, outOfFace(face, aspect, i, eye + float2(0.0, 0.48)), level(3.0)).rgb;
        float3 here = softTex.sample(smooth, from, level(1.0)).rgb;
        float3 gain = clamp(cheek / max(here, float3(0.04)), 1.0, 1.6);
        color *= mix(float3(1.0), gain, zones.r * u.care.z * 0.8);
      }
    }
    if (u.care.y > 0.01) {
      float light = luma(color);
      float tooth = zones.b * smoothstep(0.2, 0.42, light) * (1.0 - smoothstep(0.14, 0.32, color.r - color.g));
      float3 white = mix(float3(light), color, 0.35);
      white += white * (1.0 - white) * 0.7;
      color = mix(color, white, tooth * u.care.y);
    }
    color += color * (1.0 - color) * form.r * form.b * u.care.x * 0.55;
    color *= 1.0 - form.g * form.b * u.care.x * 0.22 * float3(0.85, 1.0, 1.05);
    return color;
  }

  static float3 makeup(
      constant Uniforms &u, texture2d<float, access::sample> maskTex, float3 color, float2 p, float4 soft, int i) {
    float2 at = (p - float2(-1.4, -1.0)) / 2.8;
    if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) return color;
    at = float2((at.x + float(i)) * 0.5, at.y * 0.25);
    float3 areas = maskTex.sample(smooth, at).rgb;
    float3 lines = maskTex.sample(smooth, at + float2(0.0, 0.25)).rgb;
    float light = luma(color);
    // Not beyond the outline of the face.
    areas.g *= smoothstep(0.1, 0.6, maskTex.sample(smooth, at + float2(0.0, 0.75)).b);
    // The skin's own light and shade stay visible through the color, and in a dark room
    // the color is dark too.
    color = mix(color, u.blush.rgb * 1.15 * pow(light, 0.6), areas.g * u.blush.a * 0.4);
    color = mix(color, u.shadow.rgb * (0.15 + 0.95 * light), areas.b * u.shadow.a * 0.6);
    // A narrower edge than the soft picture has, so color stays off the skin.
    areas.r = smoothstep(0.18, 0.68, areas.r);
    color = mix(color, u.lipstick.rgb * 1.6 * pow(light, 0.75), areas.r * u.lipstick.a * 0.75);
    // Lighter or darker than its surroundings, where those are known.
    float stands = u.layers > 0.5 ? light - luma(soft.rgb) : 0.0;
    // Only the white of the eye and its sparkle; the iris keeps its color, and haze stays haze.
    float white = smoothstep(0.18, 0.5, light) * (u.layers > 0.5 ? smoothstep(-0.03, 0.05, stands) : 1.0);
    color += color * (1.0 - color) * lines.b * u.lines.z * white;
    // Mostly the hairs themselves, so a brow does not turn into a painted bar.
    color *= 1.0 - 0.55 * lines.g * u.lines.y * (0.4 + 0.6 * smoothstep(0.01, 0.07, -stands));
    color = mix(color, float3(0.05, 0.03, 0.03), lines.r * u.lines.x * 0.9);
    return color;
  }

  kernel void lumoraEffects(
      texture2d<float, access::sample> inTex [[texture(0)]],
      texture2d<float, access::write> outTex [[texture(1)]],
      texture3d<float, access::sample> lutTex [[texture(2)]],
      texture2d<float, access::sample> maskTex [[texture(3)]],
      texture2d<float, access::sample> frameTex [[texture(4)]],
      texture2d<float, access::sample> softTex [[texture(5)]],
      constant Uniforms &u [[buffer(0)]],
      constant float4 *face [[buffer(1)]],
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

    float aspect = float(outTex.get_width()) / float(outTex.get_height());
    float2 from = u.faceCount > 0.5 ? reshape(u, face, aspect, uv) : uv;
    float3 color = pick(inTex, from);

    if (u.portraitBlur > 0.5) {
      float amount = smoothstep(0.18, 0.48, distance(screen, u.focus));
      if (amount > 0.01) {
        // An even spiral of samples gives a round, soft blur without visible copies.
        float3 sum = color;
        for (int i = 1; i <= 24; i++) {
          float angle = float(i) * 2.39996;
          float radius = 12.0 * amount * sqrt(float(i) / 24.0);
          sum += pick(inTex, from + float2(cos(angle), sin(angle)) * radius * u.texel);
        }
        color = sum / 25.0;
      }
    }

    float4 soft = u.layers > 0.5 ? softTex.sample(smooth, from, level(0.0)) : float4(color, 0.0);
    float skin = u.layers > 0.5 ? skinness(soft.rgb) : 0.0;
    float3 fine = float3(0.0);
    if (u.detail.z > 0.01) {
      fine = color - 0.25 * (pick(inTex, from - float2(u.texel.x, 0.0)) + pick(inTex, from + float2(u.texel.x, 0.0))
          + pick(inTex, from - float2(0.0, u.texel.y)) + pick(inTex, from + float2(0.0, u.texel.y)));
    }
    if (u.makeup > 0.5) {
      for (int i = 0; i < int(u.faceCount); i++) color = retouch(u, face, aspect, maskTex, softTex, color, inFace(face, aspect, i, from), from, soft, i);
    }
    if (u.skin.x > 0.01) {
      // Replaces calm skin by its tone. Outlines, lashes and hair keep their detail, and a little
      // of the skin's own texture stays, so it never looks like plastic.
      // Outlines are found twice: by the detail around, and by how far this pixel is from its tone.
      float3 off = abs(color - soft.rgb);
      float keep = max(smoothstep(0.035, 0.1, soft.a), smoothstep(0.04, 0.16, max(off.r, max(off.g, off.b))));
      keep = max(keep, 0.12);
      // Blotches are wider than the soft layer; where all around is calm, an even wider tone goes in.
      float4 wide = softTex.sample(smooth, from, level(3.0));
      // Hair and features close by would bleed into it.
      float around = max(max(soft.a, wide.a), softTex.sample(smooth, from, level(4.0)).a);
      float3 gap = abs(wide.rgb - soft.rgb);
      float3 tone = mix(soft.rgb, wide.rgb, 0.75 * (1.0 - smoothstep(0.03, 0.07, around))
          * (1.0 - smoothstep(0.05, 0.12, max(gap.r, max(gap.g, gap.b)))));
      float calm = u.makeup > 0.5 ? 1.0 - 0.85 * features(u, face, aspect, maskTex, from) : 1.0;
      color = mix(color, tone + (color - soft.rgb) * keep, skin * u.skin.x * calm);
    }
    if (u.detail.y > 0.01) {
      float light = luma(color);
      float local = light - luma(softTex.sample(smooth, from, level(1.0)).rgb);
      color += clamp(local, -0.09, 0.09) * u.detail.y * (1.0 - pow(abs(2.0 * light - 1.0), 3.0));
    }
    // Skin that was just smoothed must not get its grain back.
    color += clamp(fine, -0.12, 0.12) * u.detail.z * 1.6 * (1.0 - 0.75 * skin * u.skin.x);
    if (u.skin.z > 0.01) {
      float3 pink = color * float3(1.02, 0.965, 0.995) + float3(0.014, 0.0, 0.012);
      color = mix(color, pink, skin * u.skin.z);
    }
    if (u.skin.y > 0.01) {
      // A curve that lifts the middle and leaves black and white where they are.
      float3 lifted = log(1.0 + clamp(color, 0.0, 1.0) * 2.2) / log(3.2);
      lifted = mix(float3(luma(lifted)), lifted, 0.94) * float3(1.0, 0.995, 1.02);
      color = mix(color, lifted, u.skin.y * max(skin, u.skin.w));
    }
    color = clamp(color, 0.0, 1.0);

    if (u.makeup > 0.5) {
      for (int i = 0; i < int(u.faceCount); i++) color = makeup(u, maskTex, color, inFace(face, aspect, i, from), soft, i);
    }

    if (u.lutIntensity > 0.001) {
      // The table's first and last entries sit half a texel in from the edges.
      float lutSize = float(lutTex.get_width());
      float3 at = (clamp(color, 0.0, 1.0) * (lutSize - 1.0) + 0.5) / lutSize;
      float3 graded = lutTex.sample(smooth, at).rgb;
      color = mix(color, graded, u.lutIntensity);
    }

    if (u.frameOn > 0.5) {
      float2 visible = u.frameAspect > 0.05
          ? min(float2(u.frameAspect / u.outputAspect, u.outputAspect / u.frameAspect), float2(1.0))
          : float2(1.0);
      float4 frame = frameTex.sample(smooth, (uv - 0.5) / visible + 0.5);
      color = frame.rgb + color * (1.0 - frame.a);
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
