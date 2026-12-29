import AVFoundation
import Flutter
import Foundation
import UIKit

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

  /// Receives "lost" when the system takes the camera away and "recovered" once it is back.
  var onCameraState: ((String) -> Void)?
  var onHistogram: (([Double]) -> Void)?
  var onFaceVisible: ((Bool) -> Void)?
  /// Loudness from 0 to 1 while recording.
  var onAudioLevel: ((Double) -> Void)?
  private var lastAudioLevel = 0.0

  /// Kept across camera switches.
  private let effects = CameraEffects()

  /// Photos have their own renderer, so a full-size photo never touches the live preview.
  private let photoQueue = DispatchQueue(label: "com.lumora.photo", qos: .userInitiated)
  private lazy var photoRenderer = MetalPreviewRenderer(effects: effects)
  private var cameraLost = false

  private var videoRecorder: VideoRecorder?
  private var pendingStart: ((Error?) -> Void)?
  private var isFinishing = false
  private var finishWaiters: [(Result<RecordingResult, Error>) -> Void] = []
  /// A recording cut off by the system, handed over on the next stop request.
  private var interruptedRecording: Result<RecordingResult, Error>?
  private var recordingFps: Int?
  private var changedFormat = false

  /// Settings to apply again after the camera format changes.
  private var manual = ManualSettings()
  private var exposureBias: Float = 0
  private var zoomFactor = 1.0

  private struct ManualSettings {
    var iso: Int?
    var exposureNs: Int64?
    var focus: Float?
    var kelvin: Float?
  }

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
      // Recordings are tagged BT.709, so the camera must not switch to wide color by itself.
      session.automaticallyConfiguresCaptureDeviceForWideColor = false
      session.beginConfiguration()
      if session.canSetSessionPreset(.hd1920x1080) {
        session.sessionPreset = .hd1920x1080
      }
      if session.canAddInput(input) {
        session.addInput(input)
      }

      let metalRenderer = MetalPreviewRenderer(effects: self.effects)
      metalRenderer.onHistogram = self.onHistogram
      metalRenderer.onFaceVisible = self.onFaceVisible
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
      self.cameraLost = false
      self.manual = ManualSettings()
      self.exposureBias = 0
      self.zoomFactor = 1.0
      if (try? device.lockForConfiguration()) != nil {
        if device.activeFormat.supportedColorSpaces.contains(.sRGB) {
          device.activeColorSpace = .sRGB
        }
        device.unlockForConfiguration()
      }
      self.observe(session)
      session.startRunning()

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
      guard let self = self, let device = self.activeDevice else { return }
      if resetAll {
        self.manual = ManualSettings()
        guard (try? device.lockForConfiguration()) != nil else { return }
        if device.isExposureModeSupported(.continuousAutoExposure) {
          device.exposureMode = .continuousAutoExposure
        }
        if device.isFocusModeSupported(.continuousAutoFocus) {
          device.focusMode = .continuousAutoFocus
        }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
          device.whiteBalanceMode = .continuousAutoWhiteBalance
        }
        device.unlockForConfiguration()
        return
      }
      let change = ManualSettings(
        iso: iso, exposureNs: exposureTimeNs, focus: focusLensPosition, kelvin: wbKelvin
      )
      self.manual.iso = iso ?? self.manual.iso
      self.manual.exposureNs = exposureTimeNs ?? self.manual.exposureNs
      self.manual.focus = focusLensPosition ?? self.manual.focus
      self.manual.kelvin = wbKelvin ?? self.manual.kelvin
      self.apply(change, to: device)
    }
  }

  private func apply(_ settings: ManualSettings, to device: AVCaptureDevice) {
    guard (try? device.lockForConfiguration()) != nil else { return }
    defer { device.unlockForConfiguration() }
    if settings.iso != nil || settings.exposureNs != nil, device.isExposureModeSupported(.custom) {
      let format = device.activeFormat
      let targetIso = settings.iso.map {
        max(format.minISO, min(format.maxISO, Float($0)))
      } ?? AVCaptureDevice.currentISO
      // A shutter slower than one frame would lower the recorded frame rate.
      let longest = recordingFps.map {
        min(format.maxExposureDuration, CMTime(value: 1, timescale: CMTimeScale($0)))
      } ?? format.maxExposureDuration
      let duration = settings.exposureNs.map {
        max(format.minExposureDuration, min(longest, CMTime(value: $0, timescale: 1_000_000_000)))
      } ?? AVCaptureDevice.currentExposureDuration
      device.setExposureModeCustom(duration: duration, iso: targetIso, completionHandler: nil)
    }
    if let focus = settings.focus, device.isLockingFocusWithCustomLensPositionSupported {
      device.setFocusModeLocked(lensPosition: max(0, min(1, focus)), completionHandler: nil)
    }
    if let kelvin = settings.kelvin, device.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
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

  func setLut(cubeText: String?, intensity: Float) {
    effects.setLut(cubeText: cubeText, intensity: intensity)
  }

  func setLutIntensity(_ intensity: Float) {
    effects.update { $0.lutIntensity = max(0, min(1, intensity)) }
  }

  func setAssists(focusPeaking: Bool, zebras: Bool, falseColor: Bool, histogram: Bool) {
    effects.update {
      $0.focusPeaking = focusPeaking
      $0.zebras = zebras
      $0.falseColor = falseColor
      $0.histogram = histogram
    }
  }

  func setPortraitBokeh(_ enabled: Bool) { effects.update { $0.portraitBlur = enabled } }

  func setBeauty(_ settings: BeautySettings) { effects.update { $0.beauty = settings } }

  /// Shows a see-through PNG over the picture and records it, or removes it when nil.
  func setFrame(_ png: Data?) { effects.setFrame(png: png) }

  func setFrameAspect(_ aspect: Float) { effects.update { $0.frameAspect = aspect } }

  func setExposureEv(_ ev: Float) {
    sessionQueue.async { [weak self] in
      guard let self = self, let device = self.activeDevice else { return }
      self.exposureBias = ev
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
      guard let self = self, let device = self.activeDevice else { return }
      self.zoomFactor = zoom
      let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 50.0)
      let clamped = max(1.0, min(maxZoom, CGFloat(zoom)))
      try? device.lockForConfiguration()
      device.videoZoomFactor = clamped
      device.unlockForConfiguration()
    }
  }

  /// The position is in the upright preview, from the top left.
  func setFocusPoint(normX: Double, normY: Double) {
    let x = max(0, min(1, normX))
    let y = max(0, min(1, normY))
    effects.update { $0.focus = SIMD2<Float>(Float(x), Float(y)) }
    sessionQueue.async { [weak self] in
      guard let device = self?.activeDevice else { return }
      // The camera measures positions on its sensor, which lies sideways in the phone.
      let pt = CGPoint(x: y, y: 1 - x)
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

  /// Completes once the first frame has been written.
  func startRecording(
    plan: RecordingPlan,
    muted: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    let reply = { (error: Error?) in
      DispatchQueue.main.async { completion(error.map { .failure($0) } ?? .success(())) }
    }
    sessionQueue.async { [weak self] in
      guard let self = self, let device = self.activeDevice, !self.cameraLost else {
        reply(CameraFailure(
          code: "NOT_READY", message: "Camera preview must be active before recording."
        ))
        return
      }
      guard self.videoRecorder == nil, !self.isFinishing else {
        reply(CameraFailure(code: "RECORD_BUSY", message: "A recording is still in progress."))
        return
      }
      do {
        try self.configureForRecording(plan, device: device)
        let recorder = try VideoRecorder(
          plan: plan,
          directory: try Self.videoDirectory(),
          hasAudio: self.audioOutput != nil,
          muted: muted
        )
        self.interruptedRecording = nil
        self.videoRecorder = recorder
        self.pendingStart = reply
        recorder.onFirstFrame = { [weak self] in
          self?.sessionQueue.async { self?.settleStart(nil) }
        }
        self.sessionQueue.asyncAfter(deadline: .now() + 3) { [weak self, weak recorder] in
          guard let self = self, let recorder = recorder,
                self.videoRecorder === recorder, self.pendingStart != nil else { return }
          self.settleStart(CameraFailure(
            code: "RECORD_ERROR", message: "The camera delivered no frames in this format."
          ))
          self.finishRecording(recorder) { _ in }
        }
      } catch {
        self.restorePreviewFormat()
        reply(error)
      }
    }
  }

  private func settleStart(_ error: Error?) {
    pendingStart?(error)
    pendingStart = nil
  }

  /// Makes the camera deliver frames at exactly the recorded size and rate.
  private func configureForRecording(_ plan: RecordingPlan, device: AVCaptureDevice) throws {
    guard let format = VideoProfiles.format(
      for: device, width: plan.width, height: plan.height, fps: plan.fps
    ) else {
      throw CameraFailure(
        code: "UNSUPPORTED_VIDEO_CONFIG",
        message: "This camera cannot record \(plan.height)p at \(plan.fps)fps."
      )
    }
    let current = VideoProfiles.traits(device.activeFormat)
    let fits = current.width == plan.width && current.height == plan.height
      && current.isStandardRange && current.supports(fps: plan.fps)

    captureSession?.beginConfiguration()
    defer { captureSession?.commitConfiguration() }
    try device.lockForConfiguration()
    if !fits {
      device.activeFormat = format
      changedFormat = true
      if format.supportedColorSpaces.contains(.sRGB) { device.activeColorSpace = .sRGB }
    }
    let frame = CMTime(value: 1, timescale: CMTimeScale(plan.fps))
    device.activeVideoMinFrameDuration = frame
    device.activeVideoMaxFrameDuration = frame
    device.unlockForConfiguration()
    recordingFps = plan.fps
    videoOutput?.alwaysDiscardsLateVideoFrames = false
    reapplySettings(device)
  }

  private func restorePreviewFormat() {
    guard recordingFps != nil || changedFormat,
          let session = captureSession, let device = activeDevice else { return }
    session.beginConfiguration()
    if changedFormat, session.canSetSessionPreset(.hd1920x1080) {
      session.sessionPreset = .hd1920x1080
    }
    if (try? device.lockForConfiguration()) != nil {
      device.activeVideoMinFrameDuration = .invalid
      device.activeVideoMaxFrameDuration = .invalid
      device.unlockForConfiguration()
    }
    recordingFps = nil
    changedFormat = false
    videoOutput?.alwaysDiscardsLateVideoFrames = true
    session.commitConfiguration()
    reapplySettings(device)
  }

  /// A format change resets zoom and may reset manual exposure, so put the user's values back.
  private func reapplySettings(_ device: AVCaptureDevice) {
    apply(manual, to: device)
    guard (try? device.lockForConfiguration()) != nil else { return }
    let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 50)
    device.videoZoomFactor = max(1, min(maxZoom, CGFloat(zoomFactor)))
    device.setExposureTargetBias(
      max(device.minExposureTargetBias, min(device.maxExposureTargetBias, exposureBias)),
      completionHandler: nil
    )
    device.unlockForConfiguration()
  }

  func pauseRecording() { withRecorder { $0.pause(at: $1) } }

  func resumeRecording() { withRecorder { $0.resume(at: $1) } }

  private func withRecorder(_ action: @escaping (VideoRecorder, CMTime) -> Void) {
    sessionQueue.async { [weak self] in
      guard let recorder = self?.videoRecorder, let session = self?.captureSession else { return }
      let clock: CMClock?
      if #available(iOS 15.4, *) {
        clock = session.synchronizationClock
      } else {
        clock = session.masterClock
      }
      action(recorder, CMClockGetTime(clock ?? CMClockGetHostTimeClock()))
    }
  }

  func stopRecording(completion: @escaping (Result<[String: Any], Error>) -> Void) {
    let reply = { (outcome: Result<RecordingResult, Error>) in
      DispatchQueue.main.async { completion(outcome.map(\.payload)) }
    }
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      if let recorder = self.videoRecorder {
        self.finishRecording(recorder, reply)
      } else if self.isFinishing {
        self.finishWaiters.append(reply)
      } else if let saved = self.interruptedRecording {
        self.interruptedRecording = nil
        reply(saved)
      } else {
        reply(.failure(CameraFailure(code: "RECORD_FAILED", message: "No recording is active.")))
      }
    }
  }

  /// Must run on `sessionQueue`. A nil `completion` keeps the result for the next stop request.
  private func finishRecording(
    _ recorder: VideoRecorder,
    _ completion: ((Result<RecordingResult, Error>) -> Void)? = nil
  ) {
    isFinishing = true
    if let completion = completion { finishWaiters.append(completion) }
    let endBackgroundTask = Self.beginBackgroundTask()
    recorder.stop { [weak self] outcome in
      self?.sessionQueue.async {
        guard let self = self else { return }
        if self.videoRecorder === recorder { self.videoRecorder = nil }
        self.isFinishing = false
        self.restorePreviewFormat()
        let waiters = self.finishWaiters
        self.finishWaiters = []
        if waiters.isEmpty { self.interruptedRecording = outcome }
        waiters.forEach { $0(outcome) }
      }
      endBackgroundTask()
    }
  }

  /// Gives the file time to be finished when the app is sent to the background.
  private static func beginBackgroundTask() -> () -> Void {
    var id = UIBackgroundTaskIdentifier.invalid
    let end = {
      guard id != .invalid else { return }
      UIApplication.shared.endBackgroundTask(id)
      id = .invalid
    }
    DispatchQueue.main.async {
      id = UIApplication.shared.beginBackgroundTask(withName: "LumoraFinishVideo") { end() }
    }
    return { DispatchQueue.main.async { end() } }
  }

  /// Videos live outside the temporary folder, which iOS may empty at any time.
  static func videoDirectory() throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    )
    let directory = base.appendingPathComponent("LumoraVideos", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  // MARK: - Losing and recovering the camera

  private func observe(_ session: AVCaptureSession) {
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(sessionInterrupted(_:)),
      name: AVCaptureSession.wasInterruptedNotification, object: session
    )
    center.addObserver(
      self, selector: #selector(sessionInterruptionEnded(_:)),
      name: AVCaptureSession.interruptionEndedNotification, object: session
    )
    center.addObserver(
      self, selector: #selector(sessionFailed(_:)),
      name: AVCaptureSession.runtimeErrorNotification, object: session
    )
  }

  @objc private func sessionInterrupted(_ note: Notification) {
    onSession(note) { $0.handleCameraLost() }
  }

  /// iOS restarts an interrupted session by itself; make sure of it before reporting.
  @objc private func sessionInterruptionEnded(_ note: Notification) {
    onSession(note) { $0.recover($1, attempt: 0) }
  }

  @objc private func sessionFailed(_ note: Notification) {
    NSLog("LUMORA capture session failed: \(note.userInfo?[AVCaptureSessionErrorKey] ?? "unknown")")
    onSession(note) {
      $0.handleCameraLost()
      $0.recover($1, attempt: 0)
    }
  }

  private func onSession(
    _ note: Notification, _ action: @escaping (AVFoundationEngine, AVCaptureSession) -> Void
  ) {
    guard let session = note.object as? AVCaptureSession else { return }
    sessionQueue.async { [weak self] in
      guard let self = self, self.captureSession === session else { return }
      action(self, session)
    }
  }

  private func onSession(_ note: Notification, _ action: @escaping (AVFoundationEngine) -> Void) {
    onSession(note) { engine, _ in action(engine) }
  }

  private func handleCameraLost() {
    guard !cameraLost else { return }
    cameraLost = true
    settleStart(CameraFailure(code: "CAMERA_LOST", message: "The camera was interrupted."))
    if let recorder = videoRecorder, !isFinishing { finishRecording(recorder) }
    onCameraState?("lost")
  }

  private func recover(_ session: AVCaptureSession, attempt: Int) {
    guard cameraLost, captureSession === session else { return }
    if !session.isRunning { session.startRunning() }
    if session.isRunning && !session.isInterrupted {
      cameraLost = false
      onCameraState?("recovered")
    } else if !session.isInterrupted, attempt < 15 {
      let delay = min(0.3 * pow(2, Double(attempt)), 2)
      sessionQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
        self?.recover(session, attempt: attempt + 1)
      }
    }
  }

  func stopPreview() {
    sessionQueue.async { [weak self] in
      self?.stopPreviewSync()
    }
  }

  private func stopPreviewSync() {
    settleStart(CameraFailure(code: "CAMERA_CLOSED", message: "Camera was closed."))
    if let recorder = videoRecorder, !isFinishing { finishRecording(recorder) }
    videoRecorder = nil
    recordingFps = nil
    changedFormat = false
    if let session = captureSession {
      for name in [
        AVCaptureSession.wasInterruptedNotification,
        AVCaptureSession.interruptionEndedNotification,
        AVCaptureSession.runtimeErrorNotification,
      ] {
        NotificationCenter.default.removeObserver(self, name: name, object: session)
      }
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
      guard let recorder = videoRecorder else { return }
      recorder.appendAudio(sampleBuffer)
      reportAudioLevel(connection)
      return
    }
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
          let renderer = renderer,
          textureId >= 0 else {
      return
    }
    let picture = renderer.process(pixelBuffer, recording: videoRecorder != nil)
    textureRegistry.textureFrameAvailable(textureId)
    videoRecorder?.appendVideo(picture, at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
  }

  private func reportAudioLevel(_ connection: AVCaptureConnection) {
    let now = ProcessInfo.processInfo.systemUptime
    guard now - lastAudioLevel >= 0.08, let channel = connection.audioChannels.first else { return }
    lastAudioLevel = now
    onAudioLevel?(min(1, pow(10, Double(channel.averagePowerLevel) / 20) * 4.2))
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
    let values = effects.current
    photoQueue.async {
      let dims = photo.resolvedSettings.photoDimensions
      var output = (data: data, width: Int(dims.width), height: Int(dims.height))
      if !photo.isRawPhoto, PhotoEffects.isNeeded(values),
         let edited = PhotoEffects.apply(values, to: data, renderer: self.photoRenderer) {
        output = edited
      }
      let ext = photo.isRawPhoto ? "dng" : "jpg"
      let fileUrl = FileManager.default.temporaryDirectory
        .appendingPathComponent("lumora_\(Int(Date().timeIntervalSince1970 * 1000)).\(ext)")
      do {
        try output.data.write(to: fileUrl)
        DispatchQueue.main.async {
          completion?(.success([
            "originalPath": fileUrl.path,
            "width": output.width,
            "height": output.height,
          ]))
        }
      } catch {
        DispatchQueue.main.async { completion?(.failure(error)) }
      }
    }
  }
}
