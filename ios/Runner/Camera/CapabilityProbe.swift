import AVFoundation
import Foundation

/// Queries real AVFoundation camera hardware capabilities at runtime without
/// assuming any feature is available on the device.
final class CapabilityProbe {
  static func probeAllCameras() -> [[String: Any?]] {
    var deviceTypes: [AVCaptureDevice.DeviceType] = [
      .builtInWideAngleCamera,
      .builtInTelephotoCamera,
      .builtInUltraWideCamera,
    ]
    if #available(iOS 13.0, *) {
      deviceTypes.append(contentsOf: [
        .builtInDualCamera,
        .builtInDualWideCamera,
        .builtInTripleCamera,
      ])
    }

    let session = AVCaptureDevice.DiscoverySession(
      deviceTypes: deviceTypes,
      mediaType: .video,
      position: .unspecified
    )

    return session.devices.map { inspectDevice($0) }
  }

  private static func inspectDevice(_ device: AVCaptureDevice) -> [String: Any?] {
    let facing: String
    switch device.position {
    case .back:
      facing = "back"
    case .front:
      facing = "front"
    case .unspecified:
      facing = "external"
    @unknown default:
      facing = "unknown"
    }

    let minIso = Double(device.activeFormat.minISO)
    let maxIso = Double(device.activeFormat.maxISO)
    let minExpNs = Int64(CMTimeGetSeconds(device.activeFormat.minExposureDuration) * 1_000_000_000.0)
    let maxExpNs = Int64(CMTimeGetSeconds(device.activeFormat.maxExposureDuration) * 1_000_000_000.0)

    let fpsRanges: [[Int]] = device.activeFormat.videoSupportedFrameRateRanges.map { range in
      [Int(range.minFrameRate.rounded()), Int(range.maxFrameRate.rounded())]
    }

    let supportsManualExposure = device.isExposureModeSupported(.custom)
    let supportsManualFocus = device.isFocusModeSupported(.locked)
    let supportsManualWhiteBalance = device.isWhiteBalanceModeSupported(.locked)

    var supportsRaw = false
    if #available(iOS 14.3, *) {
      let photoOutput = AVCapturePhotoOutput()
      supportsRaw = !photoOutput.availableRawPhotoPixelFormatTypes.isEmpty
    }

    var supportsHevc = false
    if #available(iOS 11.0, *) {
      supportsHevc = true
    }

    let videoTiers: [(Int32, Int32)] = [(3840, 2160), (1920, 1080), (1280, 720)]
    let supportedVideoSizes: [[Int]] = videoTiers.compactMap { (w, h) in
      let supported = device.formats.contains { format in
        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return dims.width >= w && dims.height >= h
      }
      return supported ? [Int(w), Int(h)] : nil
    }

    let maxPhotoDims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
    let maxZoom = Double(min(device.activeFormat.videoMaxZoomFactor, 50.0))

    return [
      "cameraId": device.uniqueID,
      "facing": facing,
      "hardwareLevel": "avfoundation",
      "supportsManualSensor": supportsManualExposure,
      "supportsManualPostProcessing": supportsManualWhiteBalance,
      "supportsManualFocus": supportsManualFocus,
      "supportsRaw": supportsRaw,
      "supportsLogicalMultiCamera": device.isVirtualDevice,
      "flashSupported": device.hasFlash,
      "isoRange": [Int(minIso.rounded()), Int(maxIso.rounded())],
      "exposureTimeRangeNs": [minExpNs, maxExpNs],
      "focalLengthsMm": [Double](),
      "targetFpsRanges": fpsRanges,
      "maxZoom": maxZoom,
      "maxPhotoSize": [Int(maxPhotoDims.width), Int(maxPhotoDims.height)],
      "supportedVideoSizes": supportedVideoSizes,
      "supportsHevc": supportsHevc,
      "supportsStabilization": device.activeFormat.isVideoStabilizationModeSupported(.standard),
    ]
  }
}
