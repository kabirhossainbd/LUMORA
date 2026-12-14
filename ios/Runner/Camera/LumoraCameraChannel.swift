import AVFoundation
import Flutter
import UIKit

/// Versioned v1 platform channel bridge for LUMORA's native iOS camera SDK.
final class LumoraCameraChannel: NSObject {
  static let channelName = "com.lumora.camera/v1"
  static let telemetryChannelName = "com.lumora.camera/v1/telemetry"
  static let contractVersion = "1.0.0"

  private let channel: FlutterMethodChannel
  private let telemetryChannel: FlutterEventChannel
  private let thermalMonitor = ThermalMonitor()
  private let engine: AVFoundationEngine

  init(messenger: FlutterBinaryMessenger, textureRegistry: FlutterTextureRegistry) {
    self.channel = FlutterMethodChannel(
      name: LumoraCameraChannel.channelName,
      binaryMessenger: messenger
    )
    self.telemetryChannel = FlutterEventChannel(
      name: LumoraCameraChannel.telemetryChannelName,
      binaryMessenger: messenger
    )
    self.engine = AVFoundationEngine(textureRegistry: textureRegistry)
    super.init()
    self.telemetryChannel.setStreamHandler(thermalMonitor)
    self.channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getPlatformInfo":
      let version = UIDevice.current.systemVersion
      result([
        "contractVersion": LumoraCameraChannel.contractVersion,
        "platform": "ios",
        "engineVersion": LumoraEngineBridge.engineVersion(),
        "osVersion": "iOS \(version)",
      ])
    case "requestPermissions":
      AVCaptureDevice.requestAccess(for: .video) { camGranted in
        AVCaptureDevice.requestAccess(for: .audio) { micGranted in
          DispatchQueue.main.async {
            result([
              "camera": camGranted,
              "microphone": micGranted,
            ])
          }
        }
      }
    case "probeCapabilities":
      let cameras = CapabilityProbe.probeAllCameras()
      result([
        "contractVersion": LumoraCameraChannel.contractVersion,
        "platform": "ios",
        "deviceModel": UIDevice.current.model,
        "cameras": cameras,
      ])
    case "startPreview":
      let args = call.arguments as? [String: Any]
      let cameraId = args?["cameraId"] as? String ?? ""
      engine.startPreview(cameraId: cameraId) { outcome in
        switch outcome {
        case .success(let payload):
          result(payload)
        case .failure(let error):
          result(FlutterError(code: "PREVIEW_ERROR", message: error.localizedDescription, details: nil))
        }
      }
    case "stopPreview":
      engine.stopPreview()
      result(nil)
    case "setManualControls":
      let args = call.arguments as? [String: Any]
      let iso = args?["iso"] as? Int
      let expNs = (args?["exposureTimeNs"] as? NSNumber)?.int64Value
      let focus = (args?["focusDistanceDiopters"] as? NSNumber)?.floatValue
      let wbKelvin = (args?["wbKelvin"] as? NSNumber)?.floatValue
      let resetAll = args?["resetAll"] as? Bool ?? false
      engine.setManualControls(
        iso: iso,
        exposureTimeNs: expNs,
        focusLensPosition: focus,
        wbKelvin: wbKelvin,
        resetAll: resetAll
      )
      result(nil)
    case "setLut":
      let args = call.arguments as? [String: Any]
      let cubeText = args?["cubeText"] as? String
      let intensity = (args?["intensity"] as? NSNumber)?.floatValue ?? 1.0
      engine.setLut(cubeText: cubeText, intensity: intensity)
      result(nil)
    case "setFocusPoint":
      let args = call.arguments as? [String: Any]
      let x = (args?["x"] as? NSNumber)?.doubleValue ?? 0.5
      let y = (args?["y"] as? NSNumber)?.doubleValue ?? 0.5
      engine.setFocusPoint(normX: x, normY: y)
      result(nil)
    case "setFlashMode":
      let args = call.arguments as? [String: Any]
      let mode = args?["mode"] as? String ?? "off"
      engine.setFlashMode(mode)
      result(nil)
    case "setZoom":
      let args = call.arguments as? [String: Any]
      let zoom = (args?["zoom"] as? NSNumber)?.doubleValue ?? 1.0
      engine.setZoom(zoom)
      result(nil)
    case "capturePhoto":
      let args = call.arguments as? [String: Any]
      let captureRaw = args?["captureRaw"] as? Bool ?? false
      engine.capturePhoto(captureRaw: captureRaw) { outcome in
        switch outcome {
        case .success(let payload):
          result(payload)
        case .failure(let error):
          result(FlutterError(code: "CAPTURE_ERROR", message: error.localizedDescription, details: nil))
        }
      }
    case "startRecording":
      let args = call.arguments as? [String: Any]
      let bitrate = args?["bitrate"] as? Int ?? 16_000_000
      engine.startRecording(bitrate: bitrate) { outcome in
        switch outcome {
        case .success:
          result(nil)
        case .failure(let error):
          result(FlutterError(code: "RECORD_ERROR", message: error.localizedDescription, details: nil))
        }
      }
    case "stopRecording":
      engine.stopRecording { payload in
        result(payload)
      }
    case "processPhoto":
      guard let args = call.arguments as? [String: Any],
            let originalPath = args["originalPath"] as? String,
            let recipe = args["recipe"] as? [String: Any] else {
        result(FlutterError(code: "INVALID_ARGS", message: "originalPath and recipe are required.", details: nil))
        return
      }
      let cubeText = args["cubeText"] as? String
      DispatchQueue.global(qos: .userInitiated).async {
        self.processPhotoOffThread(originalPath: originalPath, recipe: recipe, cubeText: cubeText, result: result)
      }
    case "saveToGallery":
      guard let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "path is required.", details: nil))
        return
      }
      let isVideo = args["isVideo"] as? Bool ?? false
      if isVideo {
        UISaveVideoAtPathToSavedPhotosAlbum(path, nil, nil, nil)
      } else if let img = UIImage(contentsOfFile: path) {
        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
      } else {
        result(FlutterError(code: "GALLERY_ERROR", message: "Unable to load image at \(path)", details: nil))
        return
      }
      result(path)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func processPhotoOffThread(
    originalPath: String,
    recipe: [String: Any],
    cubeText: String?,
    result: @escaping FlutterResult
  ) {
    guard let image = UIImage(contentsOfFile: originalPath),
          let cgImage = image.cgImage else {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: "Unable to decode \(originalPath)", details: nil))
      }
      return
    }
    let width = cgImage.width
    let height = cgImage.height
    let bytesPerRow = width * 4
    var srcBytes = Data(count: bytesPerRow * height)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    let drew = srcBytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let base = ptr.baseAddress,
            let ctx = CGContext(
              data: base,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
        return false
      }
      ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }

    guard drew else {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: "Failed to rasterize RGBA8", details: nil))
      }
      return
    }

    var numParams: [String: NSNumber] = [:]
    for (k, v) in recipe {
      if let n = v as? NSNumber {
        numParams[k] = n
      }
    }

    guard let outData = LumoraEngineBridge.processRgba8(
      srcBytes,
      width: width,
      height: height,
      params: numParams,
      cubeText: cubeText
    ) else {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: "C++ engine processing failed", details: nil))
      }
      return
    }

    let outImage: UIImage? = outData.withUnsafeBytes { ptr in
      guard let base = ptr.baseAddress,
            let ctx = CGContext(
              data: UnsafeMutableRawPointer(mutating: base),
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ),
            let outCg = ctx.makeImage() else {
        return nil
      }
      return UIImage(cgImage: outCg, scale: image.scale, orientation: image.imageOrientation)
    }

    let origUrl = URL(fileURLWithPath: originalPath)
    let baseName = origUrl.deletingPathExtension().lastPathComponent
    let parent = origUrl.deletingLastPathComponent()
    let processedUrl = parent.appendingPathComponent("\(baseName)_processed.jpg")
    let sidecarUrl = parent.appendingPathComponent("\(baseName).lumora.json")

    guard let jpegData = outImage?.jpegData(compressionQuality: 0.95) else {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: "Failed to encode processed JPEG", details: nil))
      }
      return
    }

    do {
      try jpegData.write(to: processedUrl)
      var sidecar = recipe
      sidecar["originalPath"] = originalPath
      sidecar["processedPath"] = processedUrl.path
      sidecar["engineVersion"] = LumoraEngineBridge.engineVersion()
      let jsonData = try JSONSerialization.data(withJSONObject: sidecar, options: [.prettyPrinted])
      try jsonData.write(to: sidecarUrl)
      let hist = LumoraEngineBridge.computeLumaHistogramRgba8(
        outData,
        width: width,
        height: height,
        numBins: 32
      ).map { $0.doubleValue }
      DispatchQueue.main.async {
        result([
          "originalPath": originalPath,
          "processedPath": processedUrl.path,
          "sidecarPath": sidecarUrl.path,
          "width": width,
          "height": height,
          "histogram": hist,
        ])
      }
    } catch {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: error.localizedDescription, details: nil))
      }
    }
  }

  func dispose() {
    channel.setMethodCallHandler(nil)
    telemetryChannel.setStreamHandler(nil)
    engine.stopPreview()
  }
}
