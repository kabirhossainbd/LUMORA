import CoreMotion
import Flutter
import Foundation

/// Streams the thermal state, the horizon roll angle and camera events over the versioned
/// telemetry EventChannel. State is only touched on the main thread.
final class ThermalMonitor: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private let motion = CMMotionManager()
  private var rollDeg = 0.0

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    emit()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(thermalStateChanged),
      name: ProcessInfo.thermalStateDidChangeNotification,
      object: nil
    )
    if motion.isAccelerometerAvailable {
      motion.accelerometerUpdateInterval = 0.065
      motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
        guard let self = self, let acceleration = data?.acceleration else { return }
        let roll = Self.roll(x: acceleration.x, y: acceleration.y)
        self.rollDeg = self.rollDeg * 0.72 + roll * 0.28
        self.emit()
      }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(
      self,
      name: ProcessInfo.thermalStateDidChangeNotification,
      object: nil
    )
    motion.stopAccelerometerUpdates()
    eventSink = nil
    return nil
  }

  /// Degrees away from upright. iOS reports gravity with the opposite sign to Android, so
  /// flipping both axes gives the angle the Flutter level expects.
  static func roll(x: Double, y: Double) -> Double { atan2(-x, -y) * 180 / .pi }

  @objc private func thermalStateChanged() { emit() }

  /// Sends the current state plus `extra`, for example a histogram or "cameraState".
  func emit(_ extra: [String: Any] = [:]) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let sink = self.eventSink else { return }
      let state = ProcessInfo.processInfo.thermalState
      let level: String
      switch state {
      case .fair: level = "fair"
      case .serious: level = "serious"
      case .critical: level = "critical"
      default: level = "nominal"
      }
      let event: [String: Any] = [
        "type": "thermal",
        "level": level,
        "isThrottlingRecommended": state == .serious || state == .critical,
        "rollDeg": self.rollDeg,
      ]
      sink(event.merging(extra) { $1 })
    }
  }
}
