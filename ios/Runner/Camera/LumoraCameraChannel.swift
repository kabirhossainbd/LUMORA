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
  private let textureRegistry: FlutterTextureRegistry
  private let thermalMonitor = ThermalMonitor()
  private let engine: AVFoundationEngine
  private var videoPlayerTexture: LumoraVideoPlayerTexture?
  private var videoTextureId: Int64 = -1

  init(messenger: FlutterBinaryMessenger, textureRegistry: FlutterTextureRegistry) {
    self.channel = FlutterMethodChannel(
      name: LumoraCameraChannel.channelName,
      binaryMessenger: messenger
    )
    self.telemetryChannel = FlutterEventChannel(
      name: LumoraCameraChannel.telemetryChannelName,
      binaryMessenger: messenger
    )
    self.textureRegistry = textureRegistry
    self.engine = AVFoundationEngine(textureRegistry: textureRegistry)
    super.init()
    self.telemetryChannel.setStreamHandler(thermalMonitor)
    self.engine.onCameraState = { [weak self] in self?.thermalMonitor.emit(["cameraState": $0]) }
    self.engine.onFaceVisible = { [weak self] in self?.thermalMonitor.emit(["faceVisible": $0]) }
    self.engine.onHistogram = { [weak self] in self?.thermalMonitor.emit(["histogram": $0]) }
    self.engine.onAudioLevel = { [weak self] in self?.thermalMonitor.emit(["audioLevel": $0]) }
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
    case "getAppPrefs":
      let seen = UserDefaults.standard.bool(forKey: "lumora_onboarding_seen")
      var totalBytes: Int64 = 0
      var usedBytes: Int64 = 0
      if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
         let total = attrs[.systemSize] as? NSNumber,
         let free = attrs[.systemFreeSize] as? NSNumber {
        totalBytes = total.int64Value
        usedBytes = max(0, total.int64Value - free.int64Value)
      }
      result([
        "onboardingSeen": seen,
        "storageTotalBytes": totalBytes,
        "storageUsedBytes": usedBytes,
      ])
    case "setOnboardingSeen":
      let args = call.arguments as? [String: Any]
      let seen = args?["seen"] as? Bool ?? true
      UserDefaults.standard.set(seen, forKey: "lumora_onboarding_seen")
      result(nil)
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
    case "setLutIntensity":
      let args = call.arguments as? [String: Any]
      engine.setLutIntensity((args?["intensity"] as? NSNumber)?.floatValue ?? 1.0)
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
    case "setAssists":
      let args = call.arguments as? [String: Any]
      engine.setAssists(
        focusPeaking: args?["focusPeaking"] as? Bool ?? false,
        zebras: args?["zebras"] as? Bool ?? false,
        falseColor: args?["falseColor"] as? Bool ?? false,
        histogram: args?["histogram"] as? Bool ?? false
      )
      result(nil)
    case "setExposureEv":
      let args = call.arguments as? [String: Any]
      let ev = (args?["ev"] as? NSNumber)?.floatValue ?? 0.0
      engine.setExposureEv(ev)
      result(nil)
    case "setStabilization":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      engine.setStabilization(enabled)
      result(nil)
    case "setAeLock":
      let args = call.arguments as? [String: Any]
      let locked = args?["locked"] as? Bool ?? false
      engine.setAeLock(locked)
      result(nil)
    case "setPortraitBokeh":
      let args = call.arguments as? [String: Any]
      let enabled = args?["enabled"] as? Bool ?? false
      engine.setPortraitBokeh(enabled)
      result(nil)
    case "setBeauty":
      engine.setBeauty(BeautySettings(map: call.arguments as? [String: Any] ?? [:]))
      result(nil)
    case "setFrame":
      let args = call.arguments as? [String: Any]
      engine.setFrame((args?["png"] as? FlutterStandardTypedData)?.data)
      result(nil)
    case "setFrameAspect":
      let args = call.arguments as? [String: Any]
      let aspect = (args?["aspect"] as? NSNumber)?.floatValue ?? 0.0
      engine.setFrameAspect(aspect)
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
    case "captureBurst":
      engine.capturePhoto(captureRaw: false) { outcome in
        switch outcome {
        case .success(let payload):
          result(payload)
        case .failure(let error):
          result(FlutterError(code: "CAPTURE_ERROR", message: error.localizedDescription, details: nil))
        }
      }
    case "startRecording":
      let args = call.arguments as? [String: Any]
      let plan = RecordingPlan(
        width: args?["width"] as? Int ?? 1920,
        height: args?["height"] as? Int ?? 1080,
        fps: args?["fps"] as? Int ?? 30,
        bitrate: args?["bitrate"] as? Int ?? 16_000_000,
        useHevc: args?["useHevc"] as? Bool ?? false
      )
      engine.startRecording(plan: plan, muted: args?["muted"] as? Bool ?? false) { outcome in
        switch outcome {
        case .success:
          result(nil)
        case .failure(let error):
          result(Self.flutterError(error, fallback: "RECORD_ERROR"))
        }
      }
    case "stopRecording":
      engine.stopRecording { outcome in
        switch outcome {
        case .success(let payload):
          result(payload)
        case .failure(let error):
          result(Self.flutterError(error, fallback: "RECORD_FAILED"))
        }
      }
    case "setRecordingMuted":
      let args = call.arguments as? [String: Any]
      let muted = args?["muted"] as? Bool ?? false
      engine.setRecordingMuted(muted)
      result(nil)
    case "pauseRecording":
      engine.pauseRecording()
      result(nil)
    case "resumeRecording":
      engine.resumeRecording()
      result(nil)
    case "openVideoTexture":
      guard let args = call.arguments as? [String: Any],
            let path = args["path"] as? String,
            FileManager.default.fileExists(atPath: path) else {
        result(FlutterError(code: "INVALID_ARGS", message: "Valid video path is required.", details: nil))
        return
      }
      closeVideoTextureInternal()
      let playerTex = LumoraVideoPlayerTexture(
        url: URL(fileURLWithPath: path),
        registry: textureRegistry
      ) { payload in
        result(payload)
      }
      self.videoPlayerTexture = playerTex
      self.videoTextureId = playerTex.textureId
    case "setVideoTexturePlayback":
      let args = call.arguments as? [String: Any]
      let playing = args?["playing"] as? Bool
      let muted = args?["muted"] as? Bool
      let looping = args?["looping"] as? Bool
      let speed = (args?["speed"] as? NSNumber)?.floatValue
      videoPlayerTexture?.updatePlayback(
        playing: playing,
        muted: muted,
        looping: looping,
        speed: speed
      )
      result(nil)
    case "seekVideoTexture":
      let args = call.arguments as? [String: Any]
      let posMs = args?["positionMs"] as? Int ?? 0
      videoPlayerTexture?.seek(positionMs: posMs)
      result(nil)
    case "getVideoTexturePosition":
      result(videoPlayerTexture?.currentPosition() ?? ["positionMs": 0, "isPlaying": false])
    case "closeVideoTexture":
      closeVideoTextureInternal()
      result(nil)
    case "playVideo":
      result(nil)
    case "listSessionMedia":
      let fm = FileManager.default
      let dirs = [fm.temporaryDirectory, try? AVFoundationEngine.videoDirectory()]
      let urls = dirs.compactMap { $0 }.flatMap { dir in
        (try? fm.contentsOfDirectory(
          at: dir,
          includingPropertiesForKeys: [.contentModificationDateKey],
          options: [.skipsHiddenFiles]
        )) ?? []
      }
      let items: [[String: Any]] = urls
        .filter { url in
          let name = url.lastPathComponent
          return name.hasPrefix("lumora_") &&
            !name.hasSuffix("_preview_tmp.jpg") &&
            !name.hasSuffix("_processed.jpg") &&
            !name.hasSuffix(".thumb.jpg") &&
            (name.hasSuffix(".jpg") || name.hasSuffix(".dng") || name.hasSuffix(".mp4"))
        }
        .sorted { a, b in
          let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
          let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
          return da > db
        }
        .prefix(100)
        .map { url in
          let isVid = url.pathExtension.lowercased() == "mp4"
          let thumb = VideoRecorder.thumbnailUrl(for: url).path
          let edited = url.deletingPathExtension().path + "_processed.jpg"
          var item: [String: Any] = [
            "path": !isVid && fm.fileExists(atPath: edited) ? edited : url.path,
            "originalPath": url.path,
            "isVideo": isVid,
            "title": isVid ? "VIDEO" : (url.pathExtension.lowercased() == "dng" ? "RAW DNG" : "PHOTO"),
          ]
          if isVid, fm.fileExists(atPath: thumb) { item["thumbnailPath"] = thumb }
          return item
        }
      result(items)
    case "deleteMediaFile":
      if let args = call.arguments as? [String: Any],
         let path = args["path"] as? String {
        try? FileManager.default.removeItem(atPath: path)
        let base = (path as NSString).deletingPathExtension
        for suffix in ["_processed.jpg", "_preview_tmp.jpg", ".lumora.json"] {
          try? FileManager.default.removeItem(atPath: base + suffix)
        }
        if path.hasSuffix(".mp4") {
          let thumb = VideoRecorder.thumbnailUrl(for: URL(fileURLWithPath: path))
          try? FileManager.default.removeItem(at: thumb)
        }
      }
      result(nil)
    case "processPhoto":
      guard let args = call.arguments as? [String: Any],
            let originalPath = args["originalPath"] as? String,
            let recipe = args["recipe"] as? [String: Any] else {
        result(FlutterError(code: "INVALID_ARGS", message: "originalPath and recipe are required.", details: nil))
        return
      }
      let cubeText = args["cubeText"] as? String
      let frame = (args["frame"] as? FlutterStandardTypedData)?.data
      DispatchQueue.global(qos: .userInitiated).async {
        self.processPhotoOffThread(originalPath: originalPath, recipe: recipe, cubeText: cubeText, framePng: frame, result: result)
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

  /// The photo with upright pixels, turned clockwise and no larger than [maxEdge] (0 keeps
  /// the full size).
  static func editInput(_ photo: UIImage, maxEdge: Int, quarterTurns: Int) -> UIImage {
    var size = CGSize(width: photo.size.width * photo.scale, height: photo.size.height * photo.scale)
    let longEdge = max(size.width, size.height)
    if maxEdge > 0, longEdge > CGFloat(maxEdge) {
      let scale = CGFloat(maxEdge) / longEdge
      size = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }
    let sideways = quarterTurns % 2 != 0
    let output = sideways ? CGSize(width: size.height, height: size.width) : size
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(size: output, format: format).image { context in
      context.cgContext.translateBy(x: output.width / 2, y: output.height / 2)
      context.cgContext.rotate(by: CGFloat(quarterTurns) * .pi / 2)
      photo.draw(in: CGRect(
        x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height
      ))
    }
  }

  private func processPhotoOffThread(
    originalPath: String,
    recipe: [String: Any],
    cubeText: String?,
    framePng: Data?,
    result: @escaping FlutterResult
  ) {
    let maxEdge = (recipe["maxEdge"] as? NSNumber)?.intValue ?? 0
    let turns = (recipe["rotationQuarterTurns"] as? NSNumber)?.intValue ?? 0
    guard let photo = UIImage(contentsOfFile: originalPath),
          let cgImage = Self.editInput(photo, maxEdge: maxEdge, quarterTurns: turns).cgImage else {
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
            ) else {
        return nil
      }
      if let png = framePng, let frame = UIImage(data: png)?.cgImage {
        ctx.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
      guard let outCg = ctx.makeImage() else { return nil }
      return UIImage(cgImage: outCg)
    }

    let origUrl = URL(fileURLWithPath: originalPath)
    let baseName = origUrl.deletingPathExtension().lastPathComponent
    let parent = origUrl.deletingLastPathComponent()
    // A small preview must never replace the saved edit.
    let isPreview = maxEdge > 0
    let suffix = isPreview ? "_preview_tmp.jpg" : "_processed.jpg"
    let processedUrl = parent.appendingPathComponent("\(baseName)\(suffix)")
    let sidecarUrl = parent.appendingPathComponent("\(baseName).lumora.json")

    guard let jpegData = outImage?.jpegData(compressionQuality: isPreview ? 0.88 : 0.95) else {
      DispatchQueue.main.async {
        result(FlutterError(code: "PROCESS_ERROR", message: "Failed to encode processed JPEG", details: nil))
      }
      return
    }

    do {
      try jpegData.write(to: processedUrl)
      if !isPreview {
        var sidecar = recipe
        sidecar["originalPath"] = originalPath
        sidecar["processedPath"] = processedUrl.path
        sidecar["engineVersion"] = LumoraEngineBridge.engineVersion()
        let jsonData = try JSONSerialization.data(withJSONObject: sidecar, options: [.prettyPrinted])
        try jsonData.write(to: sidecarUrl)
      }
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

  private static func flutterError(_ error: Error, fallback: String) -> FlutterError {
    FlutterError(
      code: (error as? CameraFailure)?.code ?? fallback,
      message: error.localizedDescription,
      details: nil
    )
  }

  private func closeVideoTextureInternal() {
    if videoTextureId >= 0 {
      textureRegistry.unregisterTexture(videoTextureId)
      videoTextureId = -1
    }
    videoPlayerTexture?.dispose()
    videoPlayerTexture = nil
  }

  func dispose() {
    closeVideoTextureInternal()
    channel.setMethodCallHandler(nil)
    telemetryChannel.setStreamHandler(nil)
    engine.stopPreview()
  }
}

private final class LumoraVideoPlayerTexture: NSObject, FlutterTexture {
  private let player: AVPlayer
  private let output: AVPlayerItemVideoOutput
  private let registry: FlutterTextureRegistry
  private var displayLink: CADisplayLink?
  private var isLooping = false
  private var currentSpeed: Float = 1.0
  var textureId: Int64 = -1

  init(
    url: URL,
    registry: FlutterTextureRegistry,
    onReady: @escaping ([String: Any]) -> Void
  ) {
    let attrs: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    self.output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
    let item = AVPlayerItem(url: url)
    item.add(self.output)
    self.player = AVPlayer(playerItem: item)
    self.registry = registry
    super.init()

    self.textureId = registry.register(self)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(playerDidFinish),
      name: .AVPlayerItemDidPlayToEndTime,
      object: item
    )

    let link = CADisplayLink(target: self, selector: #selector(onTick))
    link.add(to: .main, forMode: .common)
    self.displayLink = link

    self.player.play()
    DispatchQueue.main.async {
      let track = item.asset.tracks(withMediaType: .video).first
      let size = track?.naturalSize ?? CGSize(width: 1080, height: 1920)
      let durationMs = Int(CMTimeGetSeconds(item.asset.duration) * 1000.0)
      onReady([
        "textureId": self.textureId,
        "width": Int(abs(size.width)),
        "height": Int(abs(size.height)),
        "durationMs": max(0, durationMs),
      ])
    }
  }

  @objc private func onTick() {
    let time = output.itemTime(forHostTime: CACurrentMediaTime())
    if output.hasNewPixelBuffer(forItemTime: time) {
      registry.textureFrameAvailable(textureId)
    }
  }

  @objc private func playerDidFinish() {
    if isLooping {
      player.seek(to: .zero)
      player.rate = currentSpeed
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    let time = output.itemTime(forHostTime: CACurrentMediaTime())
    guard let buf = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else {
      return nil
    }
    return Unmanaged.passRetained(buf)
  }

  func updatePlayback(playing: Bool?, muted: Bool?, looping: Bool?, speed: Float?) {
    if let looping = looping { isLooping = looping }
    if let muted = muted { player.isMuted = muted }
    if let speed = speed {
      currentSpeed = speed
      if player.rate != 0 { player.rate = speed }
    }
    if let playing = playing {
      if playing {
        player.play()
        player.rate = currentSpeed
      } else {
        player.pause()
      }
    }
  }

  func seek(positionMs: Int) {
    let t = CMTime(value: Int64(positionMs), timescale: 1000)
    player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
  }

  func currentPosition() -> [String: Any] {
    let posMs = Int(CMTimeGetSeconds(player.currentTime()) * 1000.0)
    return [
      "positionMs": max(0, posMs),
      "isPlaying": player.rate > 0,
    ]
  }

  func dispose() {
    NotificationCenter.default.removeObserver(self)
    displayLink?.invalidate()
    displayLink = nil
    player.pause()
  }
}
