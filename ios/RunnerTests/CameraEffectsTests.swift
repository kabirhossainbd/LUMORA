import simd
import CoreVideo
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Runner

/// Runs the real Metal shader on made-up pictures and checks the pixels.
class CameraEffectsTests: XCTestCase {
  private typealias Pixel = SIMD3<Int>

  private let effects = CameraEffects()
  private lazy var renderer = MetalPreviewRenderer(effects: effects)
  private let width = 1080
  private let height = 1920

  func testNothingSwitchedOnPassesTheFrameThrough() throws {
    let frame = try picture { _, _ in [90, 90, 90] }
    XCTAssertTrue(renderer.process(frame, recording: true) === frame)
    XCTAssertTrue(preview() === frame)
  }

  func testZebrasMarkBlownHighlightsOnlyInThePreview() throws {
    effects.update { $0.zebras = true }
    let frame = try picture { x, _ in x < 540 ? [255, 255, 255] : [120, 120, 120] }
    let recorded = renderer.process(frame, recording: true)
    XCTAssertTrue(recorded === frame)
    let row = (100..<140).map { pixel(preview(), $0, 900) }
    XCTAssertTrue(row.contains { $0.y < 180 && $0.x > 240 }, "red stripes")
    XCTAssertTrue(row.contains { $0.y == 255 }, "gaps between stripes")
    XCTAssertEqual(pixel(preview(), 800, 900), [120, 120, 120])
  }

  func testFocusPeakingMarksSharpEdgesOnlyInThePreview() throws {
    effects.update { $0.focusPeaking = true }
    let frame = try picture { x, _ in x < 540 ? [20, 20, 20] : [230, 230, 230] }
    XCTAssertTrue(renderer.process(frame, recording: true) === frame)
    let edge = pixel(preview(), 540, 900)
    XCTAssertGreaterThan(edge.x - edge.z, 60, "golden edge")
    XCTAssertEqual(pixel(preview(), 200, 900), [20, 20, 20])
  }

  func testFalseColorShowsExposureZones() throws {
    effects.update { $0.falseColor = true }
    let frame = try picture { x, _ in x < 540 ? [125, 125, 125] : [2, 2, 2] }
    _ = renderer.process(frame, recording: false)
    let (middle, black) = (pixel(preview(), 200, 900), pixel(preview(), 800, 900))
    XCTAssertGreaterThan(middle.y, middle.x + 100, "green for middle gray")
    XCTAssertGreaterThan(black.z, black.y + 100, "purple for crushed black")
  }

  func testPortraitKeepsTheSubjectSharpAndFollowsTheTap() throws {
    effects.update { $0.portraitBlur = true }
    let frame = try picture { x, _ in x / 8 % 2 == 0 ? [40, 40, 40] : [220, 220, 220] }
    func contrast(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> Int {
      let row = (x..<x + 32).map { pixel(buffer, $0, y).x }
      return row.max()! - row.min()!
    }
    var recorded = renderer.process(frame, recording: true)
    XCTAssertGreaterThan(contrast(recorded, 530, 960), 170)
    XCTAssertLessThan(contrast(recorded, 530, 60), 70)

    effects.update { $0.focus = [0.5, 0.05] }
    recorded = renderer.process(frame, recording: true)
    XCTAssertGreaterThan(contrast(recorded, 530, 60), 170, "top is now the subject")
    XCTAssertLessThan(contrast(recorded, 530, 1500), 70)
  }

  func testBeautySmoothsSkinButKeepsStrongEdges() throws {
    effects.update { $0.beauty.smooth = 1 }
    let frame = try picture { x, y in
      if x >= 540 { return [10, 10, 10] }
      return (x / 2 + y / 2) % 2 == 0 ? [208, 158, 128] : [192, 142, 112]
    }
    let recorded = renderer.process(frame, recording: true)
    let values = (200..<232).map { pixel(recorded, $0, 900).x }
    XCTAssertLessThan(values.max()! - values.min()!, 12, "16 before")
    XCTAssertGreaterThan(pixel(recorded, 530, 900).x - pixel(recorded, 550, 900).x, 150)
  }

  func testOverlaysAndLookTogetherRecordOnlyTheLook() throws {
    effects.update {
      $0.zebras = true
      $0.frameAspect = 1
    }
    let frame = try picture { _, _ in [255, 255, 255] }
    let recorded = renderer.process(frame, recording: true)
    XCTAssertEqual(pixel(recorded, 540, 100), [0, 0, 0], "bar above a square frame")
    XCTAssertEqual((100..<140).map { pixel(recorded, $0, 960) }.min { $0.y < $1.y }, [255, 255, 255])
    XCTAssertTrue((100..<140).contains { pixel(preview(), $0, 960).y < 180 })
  }

  func testLutReachesTheRecording() throws {
    let corners = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
    let inverted = corners.map { "\(1 - $0.0) \(1 - $0.1) \(1 - $0.2)" }.joined(separator: "\n")
    effects.setLut(cubeText: "LUT_3D_SIZE 2\n" + inverted, intensity: 1)
    let recorded = renderer.process(try picture { _, _ in [255, 255, 255] }, recording: true)
    XCTAssertEqual(pixel(recorded, 500, 500), [0, 0, 0])
  }

  /// A look that changes nothing must leave the middle tones alone too, not only the ends.
  func testNeutralLookLeavesMiddleTonesAlone() throws {
    let corners = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
    let neutral = corners.map { "\($0.0) \($0.1) \($0.2)" }.joined(separator: "\n")
    let frame = try picture { _, _ in [90, 90, 90] }
    let plain = pixel(renderer.process(frame, recording: true), 500, 500)
    effects.setLut(cubeText: "LUT_3D_SIZE 2\n" + neutral, intensity: 1)
    let graded = pixel(renderer.process(frame, recording: true), 500, 500)
    for channel in 0..<3 {
      XCTAssertEqual(Double(graded[channel]), Double(plain[channel]), accuracy: 3)
    }
  }

  func testHistogramCoversTheWholePicture() throws {
    let bins = MetalPreviewRenderer.histogram(
      try picture { x, _ in x < 540 ? [0, 0, 0] : [255, 255, 255] }
    )
    XCTAssertEqual(bins.first, 1)
    XCTAssertEqual(bins.last, 1)
    XCTAssertEqual(bins.reduce(0, +), 2)
  }

  /// A sideways 4:3 camera photo becomes an upright, cropped one with its metadata.
  func testPhotoGetsBlurCropAndKeepsMetadata() throws {
    let photo = try jpeg(width: 2016, height: 1512)
    effects.update {
      $0.portraitBlur = true
      $0.frameAspect = 1
    }
    let edited = try XCTUnwrap(PhotoEffects.apply(effects.current, to: photo, renderer: renderer))
    XCTAssertEqual(edited.width, 1512)
    XCTAssertEqual(edited.height, 1512)
    let source = try XCTUnwrap(CGImageSourceCreateWithData(edited.data as CFData, nil))
    let info = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
    XCTAssertEqual(info[kCGImagePropertyPixelWidth as String] as? Int, 1512)
    XCTAssertEqual(info[kCGImagePropertyOrientation as String] as? Int ?? 1, 1)
    let exif = try XCTUnwrap(info[kCGImagePropertyExifDictionary as String] as? [String: Any])
    XCTAssertEqual(exif[kCGImagePropertyExifExposureTime as String] as? Double, 0.01)

    effects.update {
      $0.portraitBlur = false
      $0.frameAspect = 0
    }
    XCTAssertFalse(PhotoEffects.isNeeded(effects.current))
  }

  // MARK: - Faces, on the drawn portrait that the Android tests use

  func testVisionFindsTheDrawnFace() throws {
    let faces = FaceTracker.search(try portrait())
    try XCTSkipIf(faces.isEmpty, "Vision found nothing on this simulator")
    let face = faces[0]
    XCTAssertEqual(FaceSpace.center(face.eyeLeft).y, 640 / 1440, accuracy: 0.03)
    XCTAssertEqual(FaceSpace.center(face.outerLips).y, 960 / 1440, accuracy: 0.03)
    XCTAssertLessThan(face.marks[0].x, 0.4)
    XCTAssertGreaterThan(face.marks[1].x, 0.6)
    XCTAssertGreaterThan(face.marks[4].y, 0.75)
  }

  func testMakeupAndReshapeFollowTheFace() throws {
    let before = try portrait()
    let after = try edited(before, "all") {
      $0.smooth = 0.7; $0.bright = 0.4; $0.slim = 0.6; $0.jaw = 0.5; $0.chin = 0.4; $0.eyes = 0.6
      $0.nose = 0.6; $0.lips = 0.4; $0.lipstick = 0.8; $0.blush = 0.7; $0.shadow = 0.7
      $0.liner = 0.8; $0.brows = 0.6; $0.eyeLight = 0.6
      $0.lipColor = [0.77, 0.13, 0.25]; $0.blushColor = [0.94, 0.43, 0.47]
      $0.shadowColor = [0.6, 0.31, 0.35]
    }
    XCTAssertEqual(pixel(after, 20, 20), pixel(before, 20, 20), "background")

    let lips = try edited(before, "lips") { $0.lipstick = 1; $0.lipColor = [0.78, 0.08, 0.24] }
    let (old, new) = (pixel(before, 540, 982), pixel(lips, 540, 982))
    XCTAssertGreaterThan(new.x - new.y, old.x - old.y + 30, "lips")
    for (x, y) in [(540, 500), (330, 950), (540, 1110)] {
      XCTAssertEqual(pixel(lips, x, y).y, pixel(before, x, y).y, accuracy: 4, "skin \(x),\(y)")
    }

    let care = try edited(before, "care") {
      $0.acne = 1; $0.rosy = 0.5; $0.clarity = 0.5; $0.sharpen = 0.5; $0.contour = 1; $0.teeth = 1
      $0.darkCircles = 1; $0.wrinkles = 1
    }
    XCTAssertEqual(pixel(care, 60, 60).x, pixel(before, 60, 60).x, accuracy: 3, "background")
    let rested = try edited(before, "rested") { $0.darkCircles = 1 }
    XCTAssertGreaterThan(pixel(rested, 428, 668).y, pixel(before, 428, 668).y, "under the eye")
    XCTAssertEqual(pixel(rested, 540, 500).y, pixel(before, 540, 500).y, accuracy: 2)

    let slim = try edited(before, "slim") { $0.slim = 1; $0.jaw = 1 }
    func faceWidth(_ buffer: CVPixelBuffer) -> Int {
      (0..<1080).filter { pixel(buffer, $0, 1080).x - pixel(buffer, $0, 1080).z > 25 }.count
    }
    XCTAssertLessThan(Double(faceWidth(slim)), Double(faceWidth(before)) * 0.95)
  }

  func testLivePreviewFindsTheFaceAndDrawsTheFrame() throws {
    let live = faceRenderer()
    var seen: [Bool] = []
    live.onFaceVisible = { seen.append($0) }
    let drawn = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 120)).pngData {
      UIColor.blue.setFill()
      $0.fill(CGRect(x: 0, y: 0, width: 90, height: 10))
    }
    effects.setFrame(png: drawn)
    effects.update { $0.beauty.lipstick = 1; $0.beauty.lipColor = [0.78, 0.08, 0.24] }
    let before = try portrait()
    var recorded = before
    for _ in 0..<20 {
      recorded = live.process(before, recording: true)
      Thread.sleep(forTimeInterval: 0.03)
    }
    XCTAssertEqual(seen, [true])
    let (old, new) = (pixel(before, 540, 982), pixel(recorded, 540, 982))
    XCTAssertGreaterThan(new.x - new.y, old.x - old.y + 30)
    XCTAssertGreaterThan(pixel(recorded, 540, 40).z, 200, "frame at the top")
    XCTAssertEqual(pixel(recorded, 540, 1400).x, pixel(before, 540, 1400).x, accuracy: 4)
  }

  /// Lipstick has to sit on the lips in every single picture, although the search is slow.
  func testMakeupStaysOnAMovingFace() throws {
    let still = try portrait()
    let face = knownFace()
    let live = MetalPreviewRenderer(effects: effects, tracker: FaceTracker { [self] picture in
      // As slow as on a phone, and right about the picture it was given.
      let by = (middle(picture, 0..<190) { $0.y > 200 && $0.x < 90 && $0.z < 90 } ?? 540) - 540
      Thread.sleep(forTimeInterval: 0.08)
      return [face.moved(Move(t: [by, 0]), size: [1080, 1440])]
    })
    effects.update { $0.beauty.lipstick = 1; $0.beauty.lipColor = [0.78, 0.08, 0.24] }
    var far: [Float] = []
    for n in 0..<70 {
      let by = Int(170 * sin(Float(max(0, n - 12)) * 0.22))
      let recorded = live.process(try shifted(still, by: by), recording: true)
      if n > 14 {
        let lips = middle(recorded, 760..<1200) { $0.x - $0.y > 105 }
        far.append(lips.map { abs($0 - Float(540 + by)) } ?? 999)
      }
      Thread.sleep(forTimeInterval: 0.03)
    }
    far.sort()
    let report = "typical \(far[far.count / 2]) px, worst \(far.last!) px"
    print("moving: \(report)")
    XCTAssertLessThan(far[far.count * 9 / 10], 12, report)
    XCTAssertLessThan(far.last!, 30, report)
  }

  /// A turning head shifts the mouth against the eyes; the search for motion has to see that.
  func testMotionFollowsALeaningFace() throws {
    let still = try portrait()
    let size = SIMD2<Float>(1080, 1440)
    // In pixels of the portrait: narrower, and the mouth goes further than the eyes.
    let lean = Move(
      m: simd_float2x2(columns: (SIMD2(0.95, 0.02), SIMD2(0.06, 0.97))), t: SIMD2(-10, 25)
    )
    let back = lean.m.inverse
    let leaning = try XCTUnwrap(
      MetalPreviewRenderer.makePool(width: 1080, height: 1440).flatMap(MetalPreviewRenderer.makeBuffer)
    )
    CVPixelBufferLockBaseAddress(still, .readOnly)
    CVPixelBufferLockBaseAddress(leaning, [])
    let rows = (CVPixelBufferGetBytesPerRow(still) / 4, CVPixelBufferGetBytesPerRow(leaning) / 4)
    let from = CVPixelBufferGetBaseAddress(still)!.assumingMemoryBound(to: UInt32.self)
    let to = CVPixelBufferGetBaseAddress(leaning)!.assumingMemoryBound(to: UInt32.self)
    for y in 0..<1440 {
      for x in 0..<1080 {
        let p = simd_clamp(back * (SIMD2(Float(x), Float(y)) - lean.t), .zero, size - 1)
        to[y * rows.1 + x] = from[Int(p.y) * rows.0 + Int(p.x)]
      }
    }
    CVPixelBufferUnlockBaseAddress(leaning, [])
    CVPixelBufferUnlockBaseAddress(still, .readOnly)
    let (a, b) = (GrayPicture(width: 144, height: 192), GrayPicture(width: 144, height: 192))
    a.read(still)
    b.read(leaning)
    let points = knownFace().trackPoints(size: a.size)
    let move = FaceMotion().find(from: a, to: b, points: points)
    for place in [SIMD2<Float>(428, 640), SIMD2(652, 640), SIMD2(540, 965)] {
      let found = move.apply(place * a.size / size) * size / a.size
      XCTAssertLessThan(simd_distance(found, lean.apply(place)), 6, "\(place)")
    }
  }

  /// The portrait moved sideways, with a green mark that moves with it.
  private func shifted(_ source: CVPixelBuffer, by: Int) throws -> CVPixelBuffer {
    let (width, height) = (CVPixelBufferGetWidth(source), CVPixelBufferGetHeight(source))
    let result = try XCTUnwrap(
      MetalPreviewRenderer.makePool(width: width, height: height).flatMap(MetalPreviewRenderer.makeBuffer)
    )
    CVPixelBufferLockBaseAddress(source, .readOnly)
    CVPixelBufferLockBaseAddress(result, [])
    defer {
      CVPixelBufferUnlockBaseAddress(source, .readOnly)
      CVPixelBufferUnlockBaseAddress(result, [])
    }
    for y in 0..<height {
      let from = (CVPixelBufferGetBaseAddress(source)! + y * CVPixelBufferGetBytesPerRow(source))
        .assumingMemoryBound(to: UInt32.self)
      let to = (CVPixelBufferGetBaseAddress(result)! + y * CVPixelBufferGetBytesPerRow(result))
        .assumingMemoryBound(to: UInt32.self)
      for x in 0..<width { to[x] = from[min(max(x - by, 0), width - 1)] }
      if (60..<100).contains(y) { for x in 500..<580 { to[x + by] = 0xFF00_FF00 } }
    }
    return result
  }

  private func middle(
    _ buffer: CVPixelBuffer, _ rows: Range<Int>, _ matches: (Pixel) -> Bool
  ) -> Float? {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    var (sum, count) = (0, 0)
    for y in stride(from: rows.lowerBound, to: rows.upperBound, by: 10) {
      let row = (CVPixelBufferGetBaseAddress(buffer)! + y * CVPixelBufferGetBytesPerRow(buffer))
        .assumingMemoryBound(to: UInt8.self)
      for x in stride(from: 0, to: CVPixelBufferGetWidth(buffer), by: 4)
      where matches([Int(row[x * 4 + 2]), Int(row[x * 4 + 1]), Int(row[x * 4])]) {
        sum += x
        count += 1
      }
    }
    return count < 10 ? nil : Float(sum) / Float(count)
  }

  func testRollMatchesTheAndroidLevel() {
    XCTAssertEqual(ThermalMonitor.roll(x: 0, y: -1), 0, accuracy: 0.001)
    // Leaning the phone to the left pulls gravity towards the left edge.
    XCTAssertEqual(ThermalMonitor.roll(x: -0.5, y: -0.866), 30, accuracy: 0.1)
    XCTAssertEqual(ThermalMonitor.roll(x: 0.5, y: -0.866), -30, accuracy: 0.1)
  }

  // MARK: - Helpers

  /// Uses a known face, so the shader is tested even where Vision does not run.
  private func faceRenderer() -> MetalPreviewRenderer {
    let face = knownFace()
    return MetalPreviewRenderer(effects: effects, tracker: FaceTracker { _ in [face] })
  }

  private func knownFace() -> FaceShape {
    func at(_ points: [(Float, Float)]) -> [SIMD2<Float>] {
      points.map { SIMD2($0.0 / 1080, $0.1 / 1440) }
    }
    func eye(_ x: Float) -> [SIMD2<Float>] {
      at([(x - 58, 645), (x - 25, 625), (x, 619), (x + 25, 625), (x + 58, 644), (x + 25, 656), (x, 658), (x - 25, 656)])
    }
    func brow(_ x: Float, _ s: Float) -> [SIMD2<Float>] {
      at([(x - s * 72, 566), (x, 542), (x + s * 88, 568), (x, 555), (x - s * 72, 586)])
    }
    return FaceShape(
      outerLips: at([(448, 960), (495, 936), (540, 940), (585, 936), (632, 960), (585, 988), (540, 996), (495, 988)]),
      innerLips: at([(455, 961), (540, 965), (625, 961), (540, 967)]),
      eyeLeft: eye(428), eyeRight: eye(652), browLeft: brow(428, -1), browRight: brow(652, 1),
      marks: at([(278, 700), (802, 700), (480, 840), (600, 840), (540, 1160)])
    )
  }

  private func edited(
    _ input: CVPixelBuffer, _ name: String, _ change: (inout BeautySettings) -> Void
  ) throws -> CVPixelBuffer {
    var values = CameraEffects.Values()
    change(&values.beauty)
    let result = try XCTUnwrap(faceRenderer().processPhoto(input, values: values, screenScale: [1, 1]))
    let shot = XCTAttachment(image: UIImage(ciImage: CIImage(cvPixelBuffer: result)))
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
    return result
  }

  /// Read from the source folder, which the simulator can see.
  private func portrait() throws -> CVPixelBuffer {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("portrait.jpg")
    guard let image = UIImage(contentsOfFile: file.path)?.cgImage else {
      throw XCTSkip("The portrait is only there on a simulator")
    }
    let buffer = try XCTUnwrap(
      MetalPreviewRenderer.makePool(width: image.width, height: image.height)
        .flatMap(MetalPreviewRenderer.makeBuffer)
    )
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let context = try XCTUnwrap(CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height,
      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return buffer
  }

  private func preview() -> CVPixelBuffer { renderer.copyPixelBuffer()!.takeRetainedValue() }

  private func picture(_ color: (Int, Int) -> Pixel) throws -> CVPixelBuffer {
    let buffer = try XCTUnwrap(
      MetalPreviewRenderer.makePool(width: width, height: height)
        .flatMap(MetalPreviewRenderer.makeBuffer)
    )
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let base = CVPixelBufferGetBaseAddress(buffer)!
    let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    // Every test picture repeats after four rows.
    for y in 0..<4 {
      let row = (base + y * rowBytes).assumingMemoryBound(to: UInt8.self)
      for x in 0..<width {
        let c = color(x, y)
        row[x * 4] = UInt8(c.z)
        row[x * 4 + 1] = UInt8(c.y)
        row[x * 4 + 2] = UInt8(c.x)
        row[x * 4 + 3] = 255
      }
    }
    for y in 4..<height { memcpy(base + y * rowBytes, base + (y % 4) * rowBytes, width * 4) }
    return buffer
  }

  private func pixel(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> Pixel {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let p = (CVPixelBufferGetBaseAddress(buffer)! + y * CVPixelBufferGetBytesPerRow(buffer) + x * 4)
      .assumingMemoryBound(to: UInt8.self)
    return [Int(p[2]), Int(p[1]), Int(p[0])]
  }

  func testEditStartsFromAnUprightSmallTurnedPhoto() throws {
    // Stored sideways (orientation 6), so it shows as 200 wide and 400 high.
    let photo = try XCTUnwrap(UIImage(data: jpeg(width: 400, height: 200)))
    func size(_ image: UIImage) -> [Int] {
      XCTAssertEqual(image.imageOrientation, .up)
      return [image.cgImage?.width ?? 0, image.cgImage?.height ?? 0]
    }
    let edit = LumoraCameraChannel.editInput
    XCTAssertEqual(size(edit(photo, 0, 0)), [200, 400])
    XCTAssertEqual(size(edit(photo, 0, 1)), [400, 200])
    XCTAssertEqual(size(edit(photo, 100, 0)), [50, 100])
  }

  private func jpeg(width: Int, height: Int) throws -> Data {
    let context = try XCTUnwrap(CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    context.setFillColor(red: 0.6, green: 0.4, blue: 0.3, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), [
      kCGImagePropertyOrientation: 6,
      kCGImagePropertyExifDictionary: [kCGImagePropertyExifExposureTime: 0.01],
    ] as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
