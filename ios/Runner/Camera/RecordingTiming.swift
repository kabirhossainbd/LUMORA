import CoreMedia
import Foundation

/// Maps capture times to recorded times by cutting out paused spans. Recorded times stay in
/// the capture clock, so the file starts at `start` rather than zero.
struct RecordingTimeline {
  private(set) var start: CMTime?
  private var pauses: [(from: CMTime, to: CMTime?)] = []

  mutating func mapVideo(_ time: CMTime) -> CMTime? {
    if isPaused(at: time) { return nil }
    if start == nil { start = time }
    return map(time)
  }

  /// Returns nil for sound that ends before the first video frame.
  func mapAudio(_ time: CMTime, duration: CMTime) -> CMTime? {
    guard let start = start, time + duration > start, !isPaused(at: time) else { return nil }
    return map(time)
  }

  mutating func pause(at time: CMTime) {
    if let last = pauses.last, last.to == nil { return }
    pauses.append((time, nil))
  }

  mutating func resume(at time: CMTime) {
    guard let last = pauses.last, last.to == nil else { return }
    pauses[pauses.count - 1].to = max(time, last.from)
  }

  private func isPaused(at time: CMTime) -> Bool {
    pauses.contains { time >= $0.from && ($0.to.map { time < $0 } ?? true) }
  }

  private func map(_ time: CMTime) -> CMTime? {
    guard let start = start else { return nil }
    return pauses.reduce(time) { mapped, pause in
      guard let to = pause.to, to <= time, to > start else { return mapped }
      return mapped - (to - max(pause.from, start))
    }
  }
}

/// Measures the frame rate actually written while recording.
struct FrameRateMeter {
  let interval: Double
  private var first: Double?
  private var last: Double?
  private(set) var frames = 0
  private(set) var dropped = 0

  init(targetFps: Int) { interval = 1.0 / Double(targetFps) }

  mutating func onFrame(_ time: CMTime) {
    let seconds = time.seconds
    if let last = last {
      dropped += max(0, Int(((seconds - last) / interval).rounded()) - 1)
    } else {
      first = seconds
    }
    last = seconds
    frames += 1
  }

  var averageFps: Double {
    guard let first = first, let last = last, frames > 1, last > first else { return 0 }
    return Double(frames - 1) / (last - first)
  }
}
