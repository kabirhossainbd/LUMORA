import AVFoundation
import Foundation
import VideoToolbox

/// An error with the code reported to Flutter.
struct CameraFailure: LocalizedError {
  let code: String
  let message: String
  var errorDescription: String? { message }
}

/// The parts of a camera format that decide whether it can record a given video.
struct FormatTraits {
  let width: Int
  let height: Int
  let frameRates: [ClosedRange<Double>]
  let isBinned: Bool
  /// Standard 8-bit video. HDR formats would need a different pipeline.
  let isStandardRange: Bool

  func supports(fps: Int) -> Bool { frameRates.contains { $0.contains(Double(fps)) } }
  var maxFps: Double { frameRates.map(\.upperBound).max() ?? 0 }
}

/// Finds the video sizes, frame rates and codecs that a camera can really record.
enum VideoProfiles {
  static let sizes = [(3840, 2160), (2560, 1440), (1920, 1080), (1280, 720)]
  static let frameRates = [24, 30, 60]

  /// Index of the format that delivers exactly this size and rate, or nil. Full-quality
  /// formats win over binned ones, and slower ones over those built for slow motion.
  static func pick(_ formats: [FormatTraits], width: Int, height: Int, fps: Int) -> Int? {
    formats.indices
      .filter {
        let f = formats[$0]
        return f.width == width && f.height == height && f.isStandardRange && f.supports(fps: fps)
      }
      .min {
        let (a, b) = (formats[$0], formats[$1])
        if a.isBinned != b.isBinned { return !a.isBinned }
        return a.maxFps < b.maxFps
      }
  }

  static func format(
    for device: AVCaptureDevice, width: Int, height: Int, fps: Int
  ) -> AVCaptureDevice.Format? {
    pick(device.formats.map(traits), width: width, height: height, fps: fps)
      .map { device.formats[$0] }
  }

  static func traits(_ format: AVCaptureDevice.Format) -> FormatTraits {
    let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
    let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
    return FormatTraits(
      width: Int(dims.width),
      height: Int(dims.height),
      frameRates: format.videoSupportedFrameRateRanges.map { $0.minFrameRate...$0.maxFrameRate },
      isBinned: format.isVideoBinned,
      isStandardRange: subtype == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        || subtype == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
    )
  }

  static func probe(_ device: AVCaptureDevice) -> [[String: Any]] {
    let formats = device.formats.map(traits)
    var profiles: [[String: Any]] = []
    for (width, height) in sizes {
      let rates = frameRates.filter {
        pick(formats, width: width, height: height, fps: $0) != nil
      }
      if rates.isEmpty { continue }
      let hevc = canEncode(hevc: true, width: width, height: height)
      let avc = canEncode(hevc: false, width: width, height: height)
      for fps in rates {
        // Apple requires HEVC for 4K at 60 fps.
        let avcAtRate = avc && !(height >= 2160 && fps > 30)
        guard hevc || avcAtRate else { continue }
        profiles.append([
          "width": width, "height": height, "fps": fps, "avc": avcAtRate, "hevc": hevc,
        ])
      }
    }
    return profiles
  }

  /// Asks VideoToolbox for a portrait encoder of this size.
  static func canEncode(hevc: Bool, width: Int, height: Int) -> Bool {
    var session: VTCompressionSession?
    let status = VTCompressionSessionCreate(
      allocator: nil,
      width: Int32(height),
      height: Int32(width),
      codecType: hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264,
      encoderSpecification: nil,
      imageBufferAttributes: nil,
      compressedDataAllocator: nil,
      outputCallback: nil,
      refcon: nil,
      compressionSessionOut: &session
    )
    if let session = session { VTCompressionSessionInvalidate(session) }
    return status == noErr
  }
}
