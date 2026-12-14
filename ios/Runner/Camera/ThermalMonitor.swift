import Flutter
import Foundation

/// Streams real-time thermal state updates from ProcessInfo.thermalState
/// over the versioned telemetry EventChannel.
final class ThermalMonitor: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    emitCurrentState()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(thermalStateChanged),
      name: ProcessInfo.thermalStateDidChangeNotification,
      object: nil
    )
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(
      self,
      name: ProcessInfo.thermalStateDidChangeNotification,
      object: nil
    )
    eventSink = nil
    return nil
  }

  @objc private func thermalStateChanged() {
    emitCurrentState()
  }

  private func emitCurrentState() {
    let state = ProcessInfo.processInfo.thermalState
    let level: String
    let throttle: Bool
    switch state {
    case .nominal:
      level = "nominal"
      throttle = false
    case .fair:
      level = "fair"
      throttle = false
    case .serious:
      level = "serious"
      throttle = true
    case .critical:
      level = "critical"
      throttle = true
    @unknown default:
      level = "nominal"
      throttle = false
    }
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?([
        "type": "thermal",
        "level": level,
        "isThrottlingRecommended": throttle,
      ])
    }
  }
}
