import AVFoundation
import CoreVideo
import Foundation

/// Hardware-accelerated H.264 + AAC video recorder using AVAssetWriter + VideoToolbox
/// with CMTime A/V synchronization.
final class VideoRecorder {
  private var assetWriter: AVAssetWriter?
  private var videoInput: AVAssetWriterInput?
  private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var audioInput: AVAssetWriterInput?

  private var outputUrl: URL?
  private var sessionStarted = false
  private var isRecording = false
  private var isMuted = false
  private var startWallTime: Date?
  private let writeQueue = DispatchQueue(label: "com.lumora.videowriter")

  func start(width: Int, height: Int, bitrate: Int = 16_000_000, muted: Bool = false) throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("lumora_vid_\(Int(Date().timeIntervalSince1970 * 1000)).mp4")
    outputUrl = url

    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

    let videoSettings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: bitrate,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      ],
    ]
    let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
    vInput.expectsMediaDataInRealTime = true

    let adaptorAttrs: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
    ]
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: vInput,
      sourcePixelBufferAttributes: adaptorAttrs
    )

    let audioSettings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVNumberOfChannelsKey: 1,
      AVSampleRateKey: 48_000,
      AVEncoderBitRateKey: 128_000,
    ]
    let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
    aInput.expectsMediaDataInRealTime = true

    if writer.canAdd(vInput) { writer.add(vInput) }
    if writer.canAdd(aInput) { writer.add(aInput) }

    writer.startWriting()

    self.assetWriter = writer
    self.videoInput = vInput
    self.pixelBufferAdaptor = adaptor
    self.audioInput = aInput
    self.sessionStarted = false
    self.isRecording = true
    self.isMuted = muted
    self.startWallTime = Date()
  }

  func setMuted(_ muted: Bool) {
    writeQueue.async { [weak self] in
      self?.isMuted = muted
    }
  }

  func appendVideoFrame(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
    writeQueue.async { [weak self] in
      guard let self = self,
            self.isRecording,
            let writer = self.assetWriter,
            writer.status == .writing,
            let vInput = self.videoInput,
            let adaptor = self.pixelBufferAdaptor else {
        return
      }
      if !self.sessionStarted {
        writer.startSession(atSourceTime: presentationTime)
        self.sessionStarted = true
      }
      if vInput.isReadyForMoreMediaData {
        adaptor.append(pixelBuffer, withPresentationTime: presentationTime)
      }
    }
  }

  func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
    writeQueue.async { [weak self] in
      guard let self = self,
            self.isRecording,
            !self.isMuted,
            self.sessionStarted,
            let writer = self.assetWriter,
            writer.status == .writing,
            let aInput = self.audioInput,
            aInput.isReadyForMoreMediaData else {
        return
      }
      aInput.append(sampleBuffer)
    }
  }

  func stop(completion: @escaping (String, Int) -> Void) {
    writeQueue.async { [weak self] in
      guard let self = self, self.isRecording, let writer = self.assetWriter else {
        DispatchQueue.main.async { completion("", 0) }
        return
      }
      self.isRecording = false
      let durationMs = Int((Date().timeIntervalSince(self.startWallTime ?? Date())) * 1000.0)
      let path = self.outputUrl?.path ?? ""

      self.videoInput?.markAsFinished()
      self.audioInput?.markAsFinished()
      writer.finishWriting {
        self.assetWriter = nil
        self.videoInput = nil
        self.pixelBufferAdaptor = nil
        self.audioInput = nil
        DispatchQueue.main.async {
          completion(path, durationMs)
        }
      }
    }
  }
}
