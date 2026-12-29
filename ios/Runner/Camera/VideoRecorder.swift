import AVFoundation
import CoreVideo
import Foundation
import UIKit
import VideoToolbox

/// What to record. `width` is the long side; the picture itself is stored in portrait.
struct RecordingPlan {
  let width: Int
  let height: Int
  let fps: Int
  let bitrate: Int
  let useHevc: Bool
}

struct RecordingResult {
  let url: URL
  let durationMs: Int
  let plan: RecordingPlan
  let fps: Double
  let droppedFrames: Int
  var thumbnailPath: String?

  var payload: [String: Any] {
    var map: [String: Any] = [
      "path": url.path,
      "durationMs": durationMs,
      "width": plan.width,
      "height": plan.height,
      "fps": fps,
      "droppedFrames": droppedFrames,
      "codec": plan.useHevc ? "hevc" : "avc",
    ]
    if let thumbnailPath = thumbnailPath { map["thumbnailPath"] = thumbnailPath }
    return map
  }
}

/// Hardware H.264 / HEVC + AAC recorder. Frames and sound keep their capture times, which
/// AVFoundation already reports on one shared clock.
final class VideoRecorder {
  private enum State { case recording, finishing, done }

  /// Called once, on an internal queue, when the first frame has been written.
  var onFirstFrame: (() -> Void)?

  private let plan: RecordingPlan
  private let url: URL
  private let writer: AVAssetWriter
  private let videoInput: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let audioInput: AVAssetWriterInput?
  private let queue = DispatchQueue(label: "com.lumora.videowriter", qos: .userInitiated)

  private var state = State.recording
  private var isMuted: Bool
  private var timeline = RecordingTimeline()
  private var meter: FrameRateMeter
  private var lastVideo: CMTime?
  private var audioEnd: CMTime?
  /// Sound waiting for the first frame or for the encoder.
  private var waitingAudio: [CMSampleBuffer] = []
  private var completion: ((Result<RecordingResult, Error>) -> Void)?

  private var frameDuration: CMTime { CMTime(value: 1, timescale: CMTimeScale(plan.fps)) }

  init(plan: RecordingPlan, directory: URL, hasAudio: Bool, muted: Bool) throws {
    self.plan = plan
    isMuted = muted
    meter = FrameRateMeter(targetFps: plan.fps)
    url = directory
      .appendingPathComponent("lumora_vid_\(Int(Date().timeIntervalSince1970 * 1000)).mp4")
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

    let settings: [String: Any] = [
      AVVideoCodecKey: plan.useHevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
      AVVideoWidthKey: plan.height,
      AVVideoHeightKey: plan.width,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: plan.bitrate,
        AVVideoExpectedSourceFrameRateKey: plan.fps,
        AVVideoMaxKeyFrameIntervalKey: plan.fps,
        AVVideoProfileLevelKey: plan.useHevc
          ? kVTProfileLevel_HEVC_Main_AutoLevel as String
          : AVVideoProfileLevelH264HighAutoLevel,
      ],
    ]
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
      throw CameraFailure(
        code: "UNSUPPORTED_VIDEO_CONFIG", message: "This device cannot encode this video format."
      )
    }
    videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    videoInput.expectsMediaDataInRealTime = true
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: videoInput, sourcePixelBufferAttributes: nil
    )
    writer.add(videoInput)

    if hasAudio {
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 1,
        AVSampleRateKey: 48_000,
        AVEncoderBitRateKey: 128_000,
      ])
      input.expectsMediaDataInRealTime = true
      writer.add(input)
      audioInput = input
    } else {
      audioInput = nil
    }
    guard writer.startWriting() else {
      throw writer.error ?? CameraFailure(
        code: "RECORD_ERROR", message: "Failed to start the video encoder."
      )
    }
  }

  func setMuted(_ muted: Bool) { queue.async { self.isMuted = muted } }

  /// `time` is on the capture clock, like the sample buffers.
  func pause(at time: CMTime) { queue.async { self.timeline.pause(at: time) } }

  func resume(at time: CMTime) { queue.async { self.timeline.resume(at: time) } }

  func appendVideo(_ buffer: CVPixelBuffer, at time: CMTime) {
    queue.async {
      // Frames of the previous camera format may still arrive just after a format change.
      guard self.state == .recording, self.writer.status == .writing,
            CVPixelBufferGetWidth(buffer) == self.plan.height,
            CVPixelBufferGetHeight(buffer) == self.plan.width,
            self.videoInput.isReadyForMoreMediaData else { return }
      let isFirst = self.timeline.start == nil
      guard let mapped = self.timeline.mapVideo(time) else { return }
      if let last = self.lastVideo, mapped <= last { return }
      if isFirst { self.writer.startSession(atSourceTime: mapped) }
      guard self.adaptor.append(buffer, withPresentationTime: mapped) else { return }
      self.lastVideo = mapped
      self.meter.onFrame(mapped)
      if isFirst {
        self.onFirstFrame?()
        self.onFirstFrame = nil
      }
      self.writeWaitingAudio()
    }
  }

  func appendAudio(_ sample: CMSampleBuffer) {
    queue.async {
      guard self.audioInput != nil, self.state != .done else { return }
      self.waitingAudio.append(sample)
      if self.waitingAudio.count > 200 { self.waitingAudio.removeFirst() }
      self.writeWaitingAudio()
      if self.state == .finishing, self.audioCoversVideo { self.finalize() }
    }
  }

  /// Finishes the file. The microphone runs behind the camera, so keep passing sound in
  /// until `completion` is called.
  func stop(completion: @escaping (Result<RecordingResult, Error>) -> Void) {
    queue.async {
      guard self.state == .recording else {
        completion(.failure(CameraFailure(
          code: "RECORD_FAILED", message: "Recording was already stopped."
        )))
        return
      }
      self.state = .finishing
      self.completion = completion
      if self.audioInput == nil || self.lastVideo == nil || self.audioCoversVideo {
        self.finalize()
      } else {
        self.queue.asyncAfter(deadline: .now() + 0.4) { self.finalize() }
      }
    }
  }

  private var audioCoversVideo: Bool {
    guard let audioEnd = audioEnd, let lastVideo = lastVideo else { return false }
    return audioEnd >= lastVideo + frameDuration
  }

  private func writeWaitingAudio() {
    guard let input = audioInput, timeline.start != nil, writer.status == .writing else { return }
    while let sample = waitingAudio.first, input.isReadyForMoreMediaData {
      waitingAudio.removeFirst()
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      let duration = CMSampleBufferGetDuration(sample)
      guard let mapped = timeline.mapAudio(time, duration: duration) else { continue }
      // After a pause the next sound can start inside the previous one; never write overlaps.
      if let end = audioEnd, mapped < end - CMTime(value: 5, timescale: 1000) { continue }
      guard let output = isMuted ? sample.silenced(at: mapped) : sample.retimed(to: mapped),
            input.append(output) else { continue }
      audioEnd = mapped + duration
    }
  }

  private func finalize() {
    guard state == .finishing else { return }
    state = .done
    let completion = self.completion
    self.completion = nil

    guard let start = timeline.start, let last = lastVideo, writer.status == .writing else {
      let error = writer.error
      if writer.status == .writing { writer.cancelWriting() }
      try? FileManager.default.removeItem(at: url)
      completion?(.failure(error ?? CameraFailure(
        code: "RECORD_FAILED", message: "No video frames were recorded."
      )))
      return
    }
    let end = last + frameDuration
    writer.endSession(atSourceTime: end)
    videoInput.markAsFinished()
    audioInput?.markAsFinished()
    writer.finishWriting { [self] in
      guard writer.status == .completed else {
        completion?(.failure(writer.error ?? CameraFailure(
          code: "RECORD_FAILED", message: "The video file could not be finished."
        )))
        return
      }
      completion?(.success(RecordingResult(
        url: url,
        durationMs: Int(((end - start).seconds * 1000).rounded()),
        plan: plan,
        fps: meter.averageFps,
        droppedFrames: meter.dropped,
        thumbnailPath: Self.writeThumbnail(for: url)
      )))
    }
  }

  static func thumbnailUrl(for video: URL) -> URL {
    video.deletingPathExtension().appendingPathExtension("thumb.jpg")
  }

  private static func writeThumbnail(for video: URL) -> String? {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480, height: 480)
    let target = thumbnailUrl(for: video)
    guard let image = try? generator.copyCGImage(at: .zero, actualTime: nil),
          let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85),
          (try? data.write(to: target)) != nil else { return nil }
    return target.path
  }
}

private extension CMSampleBuffer {
  func retimed(to time: CMTime) -> CMSampleBuffer? {
    var count = 0
    CMSampleBufferGetSampleTimingInfoArray(
      self, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count
    )
    var timing = [CMSampleTimingInfo](repeating: .invalid, count: count)
    CMSampleBufferGetSampleTimingInfoArray(
      self, entryCount: count, arrayToFill: &timing, entriesNeededOut: nil
    )
    let shift = time - CMSampleBufferGetPresentationTimeStamp(self)
    for i in timing.indices {
      timing[i].presentationTimeStamp = timing[i].presentationTimeStamp + shift
      timing[i].decodeTimeStamp = .invalid
    }
    var copy: CMSampleBuffer?
    CMSampleBufferCreateCopyWithNewTiming(
      allocator: nil, sampleBuffer: self, sampleTimingEntryCount: count,
      sampleTimingArray: &timing, sampleBufferOut: &copy
    )
    return copy
  }

  /// The same stretch of sound with silence in it, so muting never leaves a hole in the track.
  func silenced(at time: CMTime) -> CMSampleBuffer? {
    guard let source = CMSampleBufferGetDataBuffer(self),
          let format = CMSampleBufferGetFormatDescription(self) else { return nil }
    let length = CMBlockBufferGetDataLength(source)
    var block: CMBlockBuffer?
    guard CMBlockBufferCreateWithMemoryBlock(
      allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
      customBlockSource: nil, offsetToData: 0, dataLength: length,
      flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
    ) == noErr, let block = block,
      CMBlockBufferFillDataBytes(
        with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: length
      ) == noErr else { return nil }
    var silent: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: nil, dataBuffer: block, formatDescription: format,
      sampleCount: CMSampleBufferGetNumSamples(self), presentationTimeStamp: time,
      packetDescriptions: nil, sampleBufferOut: &silent
    )
    return silent
  }
}
