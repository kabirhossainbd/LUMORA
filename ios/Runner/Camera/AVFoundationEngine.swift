import AVFoundation
import Flutter
import Foundation

/// Native AVFoundation camera engine managing capture session, gated manual controls,
/// zero-copy Metal preview output, and original-preserving still capture.
final class AVFoundationEngine: NSObject {
  private let textureRegistry: FlutterTextureRegistry
  private let sessionQueue = DispatchQueue(label: "com.lumora.avfoundation")

  private var captureSession: AVCaptureSession?
  private var activeDevice: AVCaptureDevice?
  private var videoOutput: AVCaptureVideoDataOutput?
  private var audioOutput: AVCaptureAudioDataOutput?
  private var photoOutput: AVCapturePhotoOutput?
  private var renderer: MetalPreviewRenderer?
  private var videoRecorder: VideoRecorder?
  private var activeWidth = 1920
  private var activeHeight = 1080
  private var textureId: Int64 = -1
  private var pendingPhotoCompletion: ((Result<[String: Any], Error>) -> Void)?

  init(textureRegistry: FlutterTextureRegistry) {
    self.textureRegistry = textureRegistry
    super.init()
  }

  func startPreview(
    cameraId: String,
    completion: @escaping (Result<[String: Any], Error>) -> Void
  ) {
    let status = AVCaptureDevice.authorizationStatus(for: .video)
    switch status {
    case .authorized:
      configureAndStart(cameraId: cameraId, completion: completion)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        if granted {
          self?.configureAndStart(cameraId: cameraId, completion: completion)
        } else {
          completion(.failure(NSError(
            domain: "LUMORA",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Camera permission denied."]
          )))
        }
      }
    default:
      completion(.failure(NSError(
        domain: "LUMORA",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Camera permission denied or restricted."]
      )))
    }
  }

  private func configureAndStart(
    cameraId: String,
    completion: @escaping (Result<[String: Any], Error>) -> Void
  ) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.stopPreviewSync()

      guard let device = AVCaptureDevice(uniqueID: cameraId) ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device) else {
        DispatchQueue.main.async {
          completion(.failure(NSError(
            domain: "LUMORA",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Unable to open camera device \(cameraId)."]
          )))
        }
        return
      }

      let session = AVCaptureSession()
      session.beginConfiguration()
      if session.canSetSessionPreset(.hd1920x1080) {
        session.sessionPreset = .hd1920x1080
      }
      if session.canAddInput(input) {
        session.addInput(input)
      }

      let metalRenderer = MetalPreviewRenderer()
      let registeredId = self.textureRegistry.register(metalRenderer)

      let videoOutput = AVCaptureVideoDataOutput()
      videoOutput.videoSettings = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      ]
      videoOutput.alwaysDiscardsLateVideoFrames = true
      videoOutput.setSampleBufferDelegate(self, queue: self.sessionQueue)
      if session.canAddOutput(videoOutput) {
        session.addOutput(videoOutput)
        if let connection = videoOutput.connection(with: .video),
           connection.isVideoOrientationSupported {
          connection.videoOrientation = .portrait
        }
      }

      if let audioDevice = AVCaptureDevice.default(for: .audio),
         let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
         session.canAddInput(audioInput) {
        session.addInput(audioInput)
        let audioOut = AVCaptureAudioDataOutput()
        audioOut.setSampleBufferDelegate(self, queue: self.sessionQueue)
        if session.canAddOutput(audioOut) {
          session.addOutput(audioOut)
          self.audioOutput = audioOut
        }
      }

      let photoOut = AVCapturePhotoOutput()
      photoOut.isHighResolutionCaptureEnabled = true
      if session.canAddOutput(photoOut) {
        session.addOutput(photoOut)
        if let photoConn = photoOut.connection(with: .video),
           photoConn.isVideoOrientationSupported {
          photoConn.videoOrientation = .portrait
        }
      }
      session.commitConfiguration()

      let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
      let outW = Int(min(dims.width, dims.height))
      let outH = Int(max(dims.width, dims.height))
      self.captureSession = session
      self.activeDevice = device
      self.videoOutput = videoOutput
      self.photoOutput = photoOut
      self.renderer = metalRenderer
      self.textureId = registeredId
      self.activeWidth = outW
      self.activeHeight = outH

      session.startRunning()

      NotificationCenter.default.addObserver(
        self,
        selector: #selector(handleSessionInterruption),
        name: AVCaptureSession.wasInterruptedNotification,
        object: session
      )

      DispatchQueue.main.async {
        completion(.success([
          "textureId": registeredId,
          "width": outW,
          "height": outH,
        ]))
      }
    }
  }

  func setManualControls(
    iso: Int?,
    exposureTimeNs: Int64?,
    focusLensPosition: Float? = nil,
    wbKelvin: Float? = nil,
    resetAll: Bool = false
  ) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      try? device.lockForConfiguration()

      if resetAll {
        if device.isExposureModeSupported(.continuousAutoExposure) {
          device.exposureMode = .continuousAutoExposure
        }
        if device.isFocusModeSupported(.continuousAutoFocus) {
          device.focusMode = .continuousAutoFocus
        }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
          device.whiteBalanceMode = .continuousAutoWhiteBalance
        }
      } else {
        if (iso != nil || exposureTimeNs != nil), device.isExposureModeSupported(.custom) {
          let targetIso = iso.map {
            max(device.activeFormat.minISO, min(device.activeFormat.maxISO, Float($0)))
          } ?? AVCaptureDevice.currentISO
          let targetDuration = exposureTimeNs.map {
            CMTime(value: $0, timescale: 1_000_000_000)
          } ?? AVCaptureDevice.currentExposureDuration
          device.setExposureModeCustom(duration: targetDuration, iso: targetIso, completionHandler: nil)
        }
        if let lensPos = focusLensPosition, device.isFocusModeSupported(.locked) {
          let clamped = max(0.0, min(1.0, lensPos))
          device.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
        }
        if let kelvin = wbKelvin, device.isWhiteBalanceModeSupported(.locked) {
          let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
            temperature: max(2000.0, min(10000.0, kelvin)),
            tint: 0.0
          )
          var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
          let maxGain = device.maxWhiteBalanceGain
          gains.redGain = max(1.0, min(maxGain, gains.redGain))
          gains.greenGain = max(1.0, min(maxGain, gains.greenGain))
          gains.blueGain = max(1.0, min(maxGain, gains.blueGain))
          device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
        }
      }
      device.unlockForConfiguration()
    }
  }

  func setLut(cubeText: String?, intensity: Float) {
    renderer?.updateLut(cubeText: cubeText, intensity: intensity)
  }

  func setAssists(focusPeaking: Bool, zebras: Bool, falseColor: Bool, histogram: Bool) {
    renderer?.setAssists(
      focusPeaking: focusPeaking,
      zebras: zebras,
      falseColor: falseColor,
      histogram: histogram
    )
  }

  func setPortraitBokeh(_ enabled: Bool) {
    renderer?.setPortraitBokeh(enabled)
  }

  func setFrameAspect(_ aspect: Float) {
    renderer?.setFrameAspect(aspect)
  }

  func setExposureEv(_ ev: Float) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      let clamped = max(device.minExposureTargetBias, min(device.maxExposureTargetBias, ev))
      try? device.lockForConfiguration()
      device.setExposureTargetBias(clamped, completionHandler: nil)
      device.unlockForConfiguration()
    }
  }

  func setAeLock(_ locked: Bool) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      try? device.lockForConfiguration()
      if locked, device.isExposureModeSupported(.locked) {
        device.exposureMode = .locked
      } else if !locked, device.isExposureModeSupported(.continuousAutoExposure) {
        device.exposureMode = .continuousAutoExposure
      }
      device.unlockForConfiguration()
    }
  }

  func setStabilization(_ enabled: Bool) {
    sessionQueue.async { [weak self] in
      guard let self = self,
            let device = self.activeDevice,
            let conn = self.videoOutput?.connection(with: .video),
            conn.isVideoStabilizationSupported else { return }
      if enabled && device.activeFormat.isVideoStabilizationModeSupported(.standard) {
        conn.preferredVideoStabilizationMode = .standard
      } else {
        conn.preferredVideoStabilizationMode = .off
      }
    }
  }

  func setRecordingMuted(_ muted: Bool) {
    sessionQueue.async { [weak self] in
      self?.videoRecorder?.setMuted(muted)
    }
  }

  func setFlashMode(_ mode: String) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice, device.hasTorch else { return }
      try? device.lockForConfiguration()
      if mode == "torch" && device.isTorchModeSupported(.on) {
        device.torchMode = .on
      } else if device.isTorchModeSupported(.off) {
        device.torchMode = .off
      }
      device.unlockForConfiguration()
    }
  }

  func setZoom(_ zoom: Double) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 50.0)
      let clamped = max(1.0, min(maxZoom, CGFloat(zoom)))
      try? device.lockForConfiguration()
      device.videoZoomFactor = clamped
      device.unlockForConfiguration()
    }
  }

  func setFocusPoint(normX: Double, normY: Double) {
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      let pt = CGPoint(x: max(0.0, min(1.0, normX)), y: max(0.0, min(1.0, normY)))
      try? device.lockForConfiguration()
      if device.isFocusPointOfInterestSupported {
        device.focusPointOfInterest = pt
        if device.isFocusModeSupported(.autoFocus) {
          device.focusMode = .autoFocus
        }
      }
      if device.isExposurePointOfInterestSupported {
        device.exposurePointOfInterest = pt
        if device.isExposureModeSupported(.autoExpose) {
          device.exposureMode = .autoExpose
        }
      }
      device.unlockForConfiguration()
    }
  }

  func capturePhoto(captureRaw: Bool = false, completion: @escaping (Result<[String: Any], Error>) -> Void) {
    sessionQueue.async { [weak self] in
      guard let self = self, let photoOut = self.photoOutput else {
        DispatchQueue.main.async {
          completion(.failure(NSError(
            domain: "LUMORA",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "Photo output is not ready."]
          )))
        }
        return
      }
      self.pendingPhotoCompletion = completion
      let settings: AVCapturePhotoSettings
      if captureRaw, let rawFormat = photoOut.availableRawPhotoPixelFormatTypes.first {
        settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat)
      } else {
        settings = AVCapturePhotoSettings()
        settings.isHighResolutionPhotoEnabled = photoOut.isHighResolutionCaptureEnabled
      }
      if let device = self.activeDevice, device.hasFlash {
        if let rawFlash = AVCaptureDevice.FlashMode(rawValue: 0), photoOut.supportedFlashModes.contains(rawFlash) {
          switch device.torchMode {
          case .on:
            if photoOut.supportedFlashModes.contains(.on) { settings.flashMode = .on }
          case .auto:
            if photoOut.supportedFlashModes.contains(.auto) { settings.flashMode = .auto }
          default:
            if photoOut.supportedFlashModes.contains(.off) { settings.flashMode = .off }
          }
        }
      }
      photoOut.capturePhoto(with: settings, delegate: self)
    }
  }

  func startRecording(fps: Int = 30, bitrate: Int = 16_000_000, muted: Bool = false, completion: @escaping (Result<Void, Error>) -> Void) {
    sessionQueue.async { [weak self] in
      guard let self = self, self.captureSession != nil else {
        DispatchQueue.main.async {
          completion(.failure(NSError(
            domain: "LUMORA",
            code: 5,
            userInfo: [NSLocalizedDescriptionKey: "Camera preview must be active before recording."]
          )))
        }
        return
      }
      if self.videoRecorder != nil {
        DispatchQueue.main.async { completion(.success(())) }
        return
      }
      if let device = self.activeDevice {
        let targetFps = Double(fps)
        let supported = device.activeFormat.videoSupportedFrameRateRanges.contains {
          $0.minFrameRate <= targetFps && targetFps <= $0.maxFrameRate
        }
        if supported {
          try? device.lockForConfiguration()
          device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
          device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
          device.unlockForConfiguration()
        }
      }
      do {
        let recorder = VideoRecorder()
        try recorder.start(width: self.activeWidth, height: self.activeHeight, bitrate: bitrate, muted: muted)
        self.videoRecorder = recorder
        DispatchQueue.main.async { completion(.success(())) }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  @objc private func handleSessionInterruption() {
    sessionQueue.async { [weak self] in
      guard let self = self, let recorder = self.videoRecorder else { return }
      self.videoRecorder = nil
      recorder.stop { _, _ in }
    }
  }

  func stopRecording(completion: @escaping ([String: Any]) -> Void) {
    sessionQueue.async { [weak self] in
      guard let self = self, let recorder = self.videoRecorder else {
        DispatchQueue.main.async { completion(["path": "", "durationMs": 0]) }
        return
      }
      self.videoRecorder = nil
      recorder.stop { path, durationMs in
        completion(["path": path, "durationMs": durationMs])
      }
    }
  }

  func stopPreview() {
    sessionQueue.async { [weak self] in
      self?.stopPreviewSync()
    }
  }

  private func stopPreviewSync() {
    if let recorder = videoRecorder {
      videoRecorder = nil
      recorder.stop { _, _ in }
    }
    captureSession?.stopRunning()
    captureSession = nil
    activeDevice = nil
    videoOutput = nil
    audioOutput = nil
    photoOutput = nil
    if textureId >= 0 {
      textureRegistry.unregisterTexture(textureId)
      textureId = -1
    }
    renderer = nil
  }
}

extension AVFoundationEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    if output === audioOutput {
      videoRecorder?.appendAudioSample(sampleBuffer)
      return
    }
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
          let renderer = renderer,
          textureId >= 0 else {
      return
    }
    if renderer.processSampleBuffer(pixelBuffer) {
      textureRegistry.textureFrameAvailable(textureId)
      if let processed = renderer.latestProcessedPixelBuffer() {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        videoRecorder?.appendVideoFrame(pixelBuffer: processed, presentationTime: pts)
      }
    }
  }
}

extension AVFoundationEngine: AVCapturePhotoCaptureDelegate {
  func photoOutput(
    _ output: AVCapturePhotoOutput,
    didFinishProcessingPhoto photo: AVCapturePhoto,
    error: Error?
  ) {
    let completion = pendingPhotoCompletion
    pendingPhotoCompletion = nil
    if let error = error {
      DispatchQueue.main.async { completion?(.failure(error)) }
      return
    }
    guard let data = photo.fileDataRepresentation() else {
      DispatchQueue.main.async {
        completion?(.failure(NSError(
          domain: "LUMORA",
          code: 4,
          userInfo: [NSLocalizedDescriptionKey: "Missing original photo data."]
        )))
      }
      return
    }
    let ext = photo.isRawPhoto ? "dng" : "jpg"
    let fileUrl = FileManager.default.temporaryDirectory
      .appendingPathComponent("lumora_\(Int(Date().timeIntervalSince1970 * 1000)).\(ext)")
    do {
      try data.write(to: fileUrl)
      let dims = photo.resolvedSettings.photoDimensions
      DispatchQueue.main.async {
        completion?(.success([
          "originalPath": fileUrl.path,
          "width": Int(dims.width),
          "height": Int(dims.height),
        ]))
      }
    } catch {
      DispatchQueue.main.async { completion?(.failure(error)) }
    }
  }
}
