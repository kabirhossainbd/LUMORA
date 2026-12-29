import AVFoundation
import XCTest
@testable import Runner

/// Feeds made-up frames and sound through the real encoders and inspects the MP4 files.
/// The simulator has no camera, so camera formats still need checking on an iPhone.
class VideoRecordingTests: XCTestCase {
  private let base = CMTime(value: 5000, timescale: 1)
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("VideoRecordingTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDown() {
    try? FileManager.default.removeItem(at: directory)
  }

  func testEverySizeAndCodecIsWrittenAsAsked() throws {
    for (width, height) in VideoProfiles.sizes {
      for hevc in [false, true] {
        guard VideoProfiles.canEncode(hevc: hevc, width: width, height: height) else {
          print("SKIPPED \(height)p hevc=\(hevc): no encoder here")
          continue
        }
        let plan = plan(width, height, fps: 30, hevc: hevc)
        let result = try record(plan, seconds: 0.5)
        let video = try inspect(result.url)
        print("VIDEO \(height)p hevc=\(hevc) -> \(video) dropped=\(result.droppedFrames)")
        XCTAssertEqual(video.size, CGSize(width: height, height: width))
        XCTAssertEqual(video.codec, hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264)
        XCTAssertEqual(video.frames, 15)
        XCTAssertEqual(result.fps, 30, accuracy: 0.1)
        XCTAssertEqual(video.videoSeconds, 0.5, accuracy: 0.02)
        XCTAssertEqual(video.audioSeconds, video.videoSeconds, accuracy: 0.05)
        XCTAssertNotNil(result.thumbnailPath)
      }
    }
  }

  func testFrameRatesAreKept() throws {
    for fps in VideoProfiles.frameRates {
      let result = try record(plan(1280, 720, fps: fps), seconds: 1)
      XCTAssertEqual(try inspect(result.url).frames, fps)
      XCTAssertEqual(result.fps, Double(fps), accuracy: 0.1)
      XCTAssertEqual(result.droppedFrames, 0)
    }
  }

  /// A white flash and a beep at the same moment must still coincide after a pause.
  func testPauseIsCutOutAndSoundStaysInSync() throws {
    let result = try record(
      plan(1280, 720, fps: 30), seconds: 3, pause: 0.5...1.5, markerAt: 2.0
    )
    let video = try inspect(result.url)
    print("PAUSE \(video)")
    XCTAssertEqual(video.videoSeconds, 2, accuracy: 0.05)
    XCTAssertEqual(video.audioSeconds, 2, accuracy: 0.06)
    XCTAssertEqual(try XCTUnwrap(video.flashAt), 1.0, accuracy: 0.04)
    XCTAssertEqual(try XCTUnwrap(video.beepAt), 1.0, accuracy: 0.04)
    XCTAssertEqual(result.durationMs, 2000, accuracy: 50)
    XCTAssertEqual(result.droppedFrames, 0)
  }

  func testMutedRecordingHasASilentTrackOfFullLength() throws {
    let video = try inspect(
      record(plan(1280, 720, fps: 30), seconds: 1, markerAt: 0.5, muted: true).url
    )
    XCTAssertNil(video.beepAt)
    XCTAssertNotNil(video.flashAt)
    XCTAssertEqual(video.audioSeconds, 1, accuracy: 0.05)
  }

  func testRecordingWithoutMicrophone() throws {
    let video = try inspect(record(plan(1280, 720, fps: 30), seconds: 0.5, hasAudio: false).url)
    XCTAssertEqual(video.frames, 15)
    XCTAssertEqual(video.audioSeconds, 0)
  }

  func testStoppingWithoutFramesFailsAndLeavesNoFile() throws {
    let recorder = try VideoRecorder(
      plan: plan(1280, 720, fps: 30), directory: directory, hasAudio: true, muted: false
    )
    // A frame of the previous camera format must not end up in the file.
    recorder.appendVideo(try frame(width: 1080, height: 1920, white: false), at: base)
    XCTAssertThrowsError(try finish(recorder))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
  }

  func testFormatChoice() {
    func traits(
      _ width: Int, _ height: Int, _ maxFps: Double, binned: Bool = false, sdr: Bool = true
    ) -> FormatTraits {
      FormatTraits(
        width: width, height: height, frameRates: [1...maxFps], isBinned: binned,
        isStandardRange: sdr
      )
    }
    let formats = [
      traits(1920, 1080, 240, binned: true), traits(1920, 1080, 60), traits(1920, 1080, 30),
      traits(3840, 2160, 60, sdr: false), traits(3840, 2160, 30), traits(4032, 3024, 30),
    ]
    XCTAssertEqual(VideoProfiles.pick(formats, width: 1920, height: 1080, fps: 30), 2)
    XCTAssertEqual(VideoProfiles.pick(formats, width: 1920, height: 1080, fps: 60), 1)
    XCTAssertEqual(VideoProfiles.pick(formats, width: 3840, height: 2160, fps: 30), 4)
    XCTAssertNil(VideoProfiles.pick(formats, width: 3840, height: 2160, fps: 60))
    XCTAssertNil(VideoProfiles.pick(formats, width: 2560, height: 1440, fps: 30))
  }

  func testMeterCountsMissingFrames() {
    var meter = FrameRateMeter(targetFps: 30)
    for i in [0, 1, 2, 4, 5] { meter.onFrame(CMTime(value: CMTimeValue(i), timescale: 30)) }
    XCTAssertEqual(meter.dropped, 1)
    XCTAssertEqual(meter.averageFps, 24, accuracy: 0.01)
  }

  // MARK: - Recording

  private func plan(_ width: Int, _ height: Int, fps: Int, hevc: Bool = false) -> RecordingPlan {
    RecordingPlan(width: width, height: height, fps: fps, bitrate: 8_000_000, useHevc: hevc)
  }

  private func seconds(_ value: Double) -> CMTime {
    base + CMTime(seconds: value, preferredTimescale: 48_000)
  }

  /// Sound starts before the picture and is handed over 100 ms late, as on a real phone.
  private func record(
    _ plan: RecordingPlan, seconds length: Double, pause: ClosedRange<Double>? = nil,
    markerAt: Double? = nil, muted: Bool = false, hasAudio: Bool = true
  ) throws -> RecordingResult {
    let recorder = try VideoRecorder(
      plan: plan, directory: directory, hasAudio: hasAudio, muted: muted
    )
    let black = try frame(width: plan.height, height: plan.width, white: false)
    let white = try frame(width: plan.height, height: plan.width, white: true)
    if let pause = pause {
      recorder.pause(at: seconds(pause.lowerBound))
      recorder.resume(at: seconds(pause.upperBound))
    }
    var chunk = -10
    func feedSound(until limit: Double) throws {
      while Double(chunk) * 1024 / 48_000 < limit {
        let start = Double(chunk) * 1024 / 48_000
        if hasAudio { recorder.appendAudio(try sound(at: start, beepAt: markerAt)) }
        chunk += 1
      }
    }
    // Encoders take frames in real time; large frames need longer in the simulator.
    let pace = plan.height > 1080 ? 0.15 : 1.0 / Double(plan.fps)
    for i in 0..<Int((length * Double(plan.fps)).rounded()) {
      let time = Double(i) / Double(plan.fps)
      let isMarker = markerAt.map { time >= $0 - 0.001 && time < $0 + 0.1 } ?? false
      recorder.appendVideo(isMarker ? white : black, at: seconds(time))
      try feedSound(until: time - 0.1)
      Thread.sleep(forTimeInterval: pace)
    }
    return try finish(recorder) { try feedSound(until: length + 0.05) }
  }

  private func finish(
    _ recorder: VideoRecorder, tail: () throws -> Void = {}
  ) throws -> RecordingResult {
    let done = expectation(description: "finished")
    var outcome: Result<RecordingResult, Error>?
    recorder.stop {
      outcome = $0
      done.fulfill()
    }
    try tail()
    wait(for: [done], timeout: 30)
    return try XCTUnwrap(outcome).get()
  }

  private func frame(width: Int, height: Int, white: Bool) throws -> CVPixelBuffer {
    var created: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [
      kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ] as CFDictionary, &created)
    let buffer = try XCTUnwrap(created)
    CVPixelBufferLockBaseAddress(buffer, [])
    memset(
      CVPixelBufferGetBaseAddress(buffer), white ? 255 : 0,
      CVPixelBufferGetBytesPerRow(buffer) * height
    )
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
  }

  private func sound(at start: Double, beepAt: Double?) throws -> CMSampleBuffer {
    let samples: [Int16] = (0..<1024).map { i in
      let time = start + Double(i) / 48_000
      guard let beep = beepAt, time >= beep, time < beep + 0.1 else { return 0 }
      return Int16(20_000 * sin(time * 1000 * 2 * .pi))
    }
    var description = AudioStreamBasicDescription(
      mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
      mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
      mBitsPerChannel: 16, mReserved: 0
    )
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
      allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
      magicCookie: nil, extensions: nil, formatDescriptionOut: &format
    )
    var block: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(
      allocator: nil, memoryBlock: nil, blockLength: 2048, blockAllocator: nil,
      customBlockSource: nil, offsetToData: 0, dataLength: 2048,
      flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
    )
    CMBlockBufferReplaceDataBytes(
      with: samples, blockBuffer: try XCTUnwrap(block), offsetIntoDestination: 0, dataLength: 2048
    )
    var sample: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: nil, dataBuffer: try XCTUnwrap(block), formatDescription: try XCTUnwrap(format),
      sampleCount: 1024, presentationTimeStamp: seconds(start), packetDescriptions: nil,
      sampleBufferOut: &sample
    )
    return try XCTUnwrap(sample)
  }

  // MARK: - Inspection

  private struct Inspection {
    var size = CGSize.zero
    var codec: CMVideoCodecType = 0
    var frames = 0
    var videoSeconds = 0.0
    var audioSeconds = 0.0
    var flashAt: Double?
    var beepAt: Double?
  }

  private func inspect(_ url: URL) throws -> Inspection {
    let asset = AVURLAsset(url: url)
    let track = try XCTUnwrap(asset.tracks(withMediaType: .video).first)
    var found = Inspection()
    found.size = track.naturalSize
    // swiftlint:disable:next force_cast
    found.codec = CMFormatDescriptionGetMediaSubType(track.formatDescriptions[0] as! CMFormatDescription)
    found.videoSeconds = track.timeRange.duration.seconds

    try read(asset, track, [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]) { sample in
      guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
      found.frames += 1
      CVPixelBufferLockBaseAddress(buffer, .readOnly)
      let first = CVPixelBufferGetBaseAddress(buffer)!.load(as: UInt8.self)
      CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
      if first > 128, found.flashAt == nil {
        found.flashAt = CMSampleBufferGetPresentationTimeStamp(sample).seconds
      }
    }
    if let audio = asset.tracks(withMediaType: .audio).first {
      found.audioSeconds = audio.timeRange.duration.seconds
      try read(asset, audio, [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ]) { sample in
        guard found.beepAt == nil, let block = CMSampleBufferGetDataBuffer(sample) else { return }
        var data = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
        CMBlockBufferCopyDataBytes(
          block, atOffset: 0, dataLength: data.count * 2, destination: &data
        )
        if let index = data.firstIndex(where: { abs(Int($0)) > 6000 }) {
          found.beepAt = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            + Double(index) / 48_000
        }
      }
    }
    return found
  }

  private func read(
    _ asset: AVAsset, _ track: AVAssetTrack, _ settings: [String: Any],
    _ visit: (CMSampleBuffer) -> Void
  ) throws {
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    reader.add(output)
    XCTAssertTrue(reader.startReading())
    while let sample = output.copyNextSampleBuffer() { visit(sample) }
    XCTAssertEqual(reader.status, .completed)
  }
}
