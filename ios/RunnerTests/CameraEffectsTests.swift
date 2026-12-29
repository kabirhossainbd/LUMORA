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
    effects.update { $0.beauty = 1 }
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

  func testRollMatchesTheAndroidLevel() {
    XCTAssertEqual(ThermalMonitor.roll(x: 0, y: -1), 0, accuracy: 0.001)
    // Leaning the phone to the left pulls gravity towards the left edge.
    XCTAssertEqual(ThermalMonitor.roll(x: -0.5, y: -0.866), 30, accuracy: 0.1)
    XCTAssertEqual(ThermalMonitor.roll(x: 0.5, y: -0.866), -30, accuracy: 0.1)
  }

  // MARK: - Helpers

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
