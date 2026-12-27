package com.example.lumora.camera

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaRecorder
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

data class RecordingResult(
    val path: String,
    val durationMs: Long,
    val width: Int,
    val height: Int,
    val fps: Double,
    val droppedFrames: Int,
    val codec: String,
)

/**
 * Hardware H.264 / HEVC + AAC recorder. Video and audio are stamped with their real
 * capture times on one shared [RecordingTimeline].
 */
class VideoRecorder(
    private val context: Context,
    private val plan: VideoPlan,
    private val bitrate: Int,
    portrait: Boolean,
    initialMuted: Boolean = false,
    private val onAudioLevel: ((Float) -> Unit)? = null,
) {
    @Volatile
    var isMuted: Boolean = initialMuted

    /** True when a portrait picture is encoded sideways for a landscape-only encoder. */
    val rotated = portrait && plan.encoder.rotated
    private val encodePortrait = portrait && !rotated
    val encodeWidth = if (encodePortrait) plan.size.height else plan.size.width
    val encodeHeight = if (encodePortrait) plan.size.width else plan.size.height

    private val timeline = RecordingTimeline()
    private val cameraClock = CameraClock()
    private val meter = FrameRateMeter(plan.fps)
    private val isRecording = AtomicBoolean(false)

    private var outputFile: File? = null
    private var writer: Mp4Writer? = null
    private var videoCodec: MediaCodec? = null
    private var audioCodec: MediaCodec? = null
    private var audioRecord: AudioRecord? = null
    private var inputSurface: Surface? = null
    private var videoThread: Thread? = null
    private var audioThread: Thread? = null

    @Volatile
    private var lastVideoPtsNs = -1L

    /** Capture time of the first usable sound, or -1 while the microphone warms up. */
    @Volatile
    private var firstAudioNs = -1L
    private var micDeadlineNs = 0L

    fun start(): Surface {
        val file = File(context.filesDir, "lumora_vid_${System.currentTimeMillis()}.mp4")
        outputFile = file
        try {
            val surface = startVideoEncoder()
            startAudio()
            val mp4 = Mp4Writer(file, orientationHint = if (rotated) 90 else 0)
            writer = mp4
            File(context.filesDir, LOCK_FILE_NAME).writeText(file.absolutePath)
            micDeadlineNs = SystemClock.elapsedRealtimeNanos() + MIC_WARMUP_TIMEOUT_NS
            isRecording.set(true)
            videoThread = Thread({ videoLoop(mp4) }, "LumoraVideoDrain").apply { start() }
            audioThread = Thread({ audioLoop(mp4) }, "LumoraAudioLoop").apply { start() }
            return surface
        } catch (err: Throwable) {
            release()
            file.delete()
            throw err
        }
    }

    private fun startVideoEncoder(): Surface {
        val format = MediaFormat.createVideoFormat(plan.mime, encodeWidth, encodeHeight).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, plan.encoder.bitrateRange.clamp(bitrate))
            setInteger(MediaFormat.KEY_FRAME_RATE, plan.fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            setInteger(MediaFormat.KEY_PRIORITY, 0)
            setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
            setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
            setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        }
        val codec = MediaCodec.createByCodecName(plan.encoder.name)
        videoCodec = codec
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        return codec.createInputSurface().also {
            inputSurface = it
            codec.start()
        }
    }

    @SuppressLint("MissingPermission")
    private fun startAudio() {
        val minBuffer = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.CAMCORDER,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuffer * 4, 16_384),
        )
        audioRecord = recorder
        check(recorder.state == AudioRecord.STATE_INITIALIZED) { "Microphone is unavailable." }

        val format = MediaFormat
            .createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, SAMPLE_RATE, 1)
            .apply {
                setInteger(
                    MediaFormat.KEY_AAC_PROFILE,
                    MediaCodecInfo.CodecProfileLevel.AACObjectLC,
                )
                setInteger(MediaFormat.KEY_BIT_RATE, 128_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
            }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        audioCodec = codec
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
        recorder.startRecording()
        check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
            "Microphone is in use by another app."
        }
    }

    /** Output timestamp for a camera frame, or null if the frame must not be recorded. */
    fun videoPtsNs(sensorNs: Long): Long? {
        if (!isRecording.get()) return null
        val nowNs = SystemClock.elapsedRealtimeNanos()
        val captureNs = cameraClock.toElapsedRealtimeNs(sensorNs, nowNs, System.nanoTime())
        if (lastVideoPtsNs < 0 && nowNs < micDeadlineNs) {
            // Begin on a frame that already has sound, so the opening is never silent.
            val audioNs = firstAudioNs
            if (audioNs < 0 || captureNs < audioNs) return null
        }
        val pts = timeline.mapVideo(captureNs) ?: return null
        if (pts <= lastVideoPtsNs) return null
        lastVideoPtsNs = pts
        meter.onFrame(pts)
        return pts
    }

    fun pause() = timeline.pause(SystemClock.elapsedRealtimeNanos())

    fun resume() = timeline.resume(SystemClock.elapsedRealtimeNanos())

    /** Detach the GL surface before calling. Blocks until the file is finalized. */
    fun stop(): RecordingResult {
        check(isRecording.getAndSet(false)) { "Recording was not running." }
        runCatching { videoCodec?.signalEndOfInputStream() }
        videoThread?.join(MAX_FINALIZE_MS)
        audioThread?.join(DRAIN_TIMEOUT_MS + 1000)

        val playable = writer?.finish() == true
        val failure = writer?.failure
        release()
        File(context.filesDir, LOCK_FILE_NAME).delete()

        val file = outputFile
        if (file == null || !playable) {
            file?.delete()
            throw IllegalStateException(failure?.message ?: "No video frames were recorded.")
        }
        if (failure != null) Log.w(TAG, "Recording was cut short", failure)

        val result = RecordingResult(
            path = file.absolutePath,
            durationMs = (lastVideoPtsNs + 1_000_000_000L / plan.fps) / 1_000_000L,
            width = plan.size.width,
            height = plan.size.height,
            fps = meter.averageFps(),
            droppedFrames = meter.dropped,
            codec = if (plan.mime == MediaFormat.MIMETYPE_VIDEO_HEVC) "hevc" else "avc",
        )
        Log.i(TAG, "Recorded $result (target ${plan.fps}fps, ${meter.frames} frames)")
        return result
    }

    private fun videoLoop(mp4: Mp4Writer) {
        val codec = videoCodec ?: return
        val info = MediaCodec.BufferInfo()
        var deadlineMs = 0L
        var lastDrainedUs = -1L
        try {
            while (true) {
                if (!isRecording.get()) {
                    // A slow encoder may take as long as it needs while it still makes progress.
                    val now = SystemClock.elapsedRealtime()
                    if (deadlineMs == 0L || info.presentationTimeUs != lastDrainedUs) {
                        deadlineMs = now + DRAIN_TIMEOUT_MS
                        lastDrainedUs = info.presentationTimeUs
                    }
                    if (now > deadlineMs) return
                }
                if (drainOnce(codec, info, mp4, video = true, timeoutUs = 10_000)) return
            }
        } catch (err: Throwable) {
            Log.e(TAG, "Video encoder failed", err)
        }
    }

    private fun audioLoop(mp4: Mp4Writer) {
        val recorder = audioRecord ?: return
        val codec = audioCodec ?: return
        val pcm = ByteArray(2048)
        val info = MediaCodec.BufferInfo()
        val clock = AudioClock(SAMPLE_RATE)
        val timestamp = AudioTimestamp()
        val waiting = ArrayDeque<Pair<Long, ByteArray>>()
        var framesRead = 0L
        var lastPtsUs = -1L
        var lastLevelMs = 0L
        try {
            var tailDeadlineMs = 0L
            while (true) {
                if (!isRecording.get()) {
                    // The microphone runs behind the camera: read on until sound covers the last frame.
                    val now = SystemClock.elapsedRealtime()
                    if (tailDeadlineMs == 0L) tailDeadlineMs = now + AUDIO_TAIL_TIMEOUT_MS
                    if (now > tailDeadlineMs || lastPtsUs * 1000L >= lastVideoPtsNs) break
                }
                val read = recorder.read(pcm, 0, pcm.size)
                if (read < 0) error("AudioRecord.read returned $read")
                val frames = read / 2
                if (frames == 0) continue

                val hasTimestamp =
                    recorder.getTimestamp(timestamp, AudioTimestamp.TIMEBASE_BOOTTIME) ==
                        AudioRecord.SUCCESS
                val nowNs = SystemClock.elapsedRealtimeNanos()
                val measuredNs = if (hasTimestamp) {
                    timestamp.nanoTime +
                        (framesRead - timestamp.framePosition) * 1_000_000_000L / SAMPLE_RATE
                } else {
                    nowNs - frames * 1_000_000_000L / SAMPLE_RATE
                }
                framesRead += frames
                // Without a hardware timestamp the position is only a guess, so wait for one.
                if (firstAudioNs < 0 && !hasTimestamp && nowNs < micDeadlineNs) continue
                val chunkNs = clock.chunkStartNs(measuredNs, frames)
                if (firstAudioNs < 0) {
                    firstAudioNs = chunkNs
                    Log.i(TAG, "Microphone ready, hardware timestamps: $hasTimestamp")
                }
                if (isMuted) pcm.fill(0, 0, read)
                // Sound usually arrives before the camera frame captured at the same moment,
                // so keep it until the first frame shows where the recording starts.
                waiting.add(chunkNs to pcm.copyOf(read))
                if (!timeline.hasStarted && waiting.size > MAX_WAITING_CHUNKS) waiting.removeFirst()
                val nowMs = SystemClock.elapsedRealtime()
                if (onAudioLevel != null && nowMs - lastLevelMs >= 80L) {
                    lastLevelMs = nowMs
                    onAudioLevel.invoke(level(pcm, read))
                }

                while (timeline.hasStarted && waiting.isNotEmpty()) {
                    val (captureNs, data) = waiting.removeFirst()
                    val ptsNs = timeline.mapAudio(captureNs) ?: continue
                    // Retry while draining so a busy encoder never costs us audio.
                    var index = codec.dequeueInputBuffer(10_000)
                    var attempts = 0
                    while (index < 0 && attempts++ < 50) {
                        drainOnce(codec, info, mp4, video = false, timeoutUs = 0)
                        index = codec.dequeueInputBuffer(10_000)
                    }
                    if (index >= 0) {
                        lastPtsUs = maxOf(ptsNs / 1000L, lastPtsUs + 1)
                        codec.getInputBuffer(index)?.apply {
                            clear()
                            put(data)
                        }
                        codec.queueInputBuffer(index, 0, data.size, lastPtsUs, 0)
                    }
                }
                drainOnce(codec, info, mp4, video = false, timeoutUs = 0)
            }

            val deadlineMs = SystemClock.elapsedRealtime() + DRAIN_TIMEOUT_MS
            var eosSent = false
            while (SystemClock.elapsedRealtime() < deadlineMs) {
                if (!eosSent) {
                    val index = codec.dequeueInputBuffer(10_000)
                    if (index >= 0) {
                        codec.queueInputBuffer(
                            index, 0, 0, lastPtsUs + 1, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                        )
                        eosSent = true
                    }
                }
                if (drainOnce(codec, info, mp4, video = false, timeoutUs = 10_000)) return
            }
        } catch (err: Throwable) {
            Log.e(TAG, "Audio capture failed; continuing without sound", err)
            mp4.audioUnavailable()
        }
    }

    /** Writes every encoded buffer currently available. Returns true at end of stream. */
    private fun drainOnce(
        codec: MediaCodec,
        info: MediaCodec.BufferInfo,
        mp4: Mp4Writer,
        video: Boolean,
        timeoutUs: Long,
    ): Boolean {
        while (true) {
            val index = codec.dequeueOutputBuffer(info, timeoutUs)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                mp4.addTrack(video, codec.outputFormat)
            } else if (index >= 0) {
                val isConfig = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                if (info.size > 0 && !isConfig) {
                    codec.getOutputBuffer(index)?.let { mp4.write(video, it, info) }
                }
                codec.releaseOutputBuffer(index, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
            } else {
                return false
            }
        }
    }

    private fun level(pcm: ByteArray, size: Int): Float {
        var sum = 0.0
        for (i in 0 until size - 1 step 2) {
            val s = ((pcm[i + 1].toInt() shl 8) or (pcm[i].toInt() and 0xFF)).toDouble()
            sum += s * s
        }
        val rms = kotlin.math.sqrt(sum / (size / 2)) / 32768.0
        return (rms * 4.2).toFloat().coerceIn(0f, 1f)
    }

    private fun release() {
        runCatching { audioRecord?.stop() }
        runCatching { audioRecord?.release() }
        audioRecord = null
        runCatching { videoCodec?.stop() }
        runCatching { videoCodec?.release() }
        videoCodec = null
        runCatching { audioCodec?.stop() }
        runCatching { audioCodec?.release() }
        audioCodec = null
        inputSurface?.release()
        inputSurface = null
        writer = null
    }

    companion object {
        const val LOCK_FILE_NAME = "lumora_active_recording.lock"
        private const val TAG = "LumoraRecorder"
        private const val SAMPLE_RATE = 48_000
        private const val MAX_WAITING_CHUNKS = 100
        private const val MIC_WARMUP_TIMEOUT_NS = 700_000_000L
        private const val DRAIN_TIMEOUT_MS = 3_000L
        private const val MAX_FINALIZE_MS = 15_000L
        private const val AUDIO_TAIL_TIMEOUT_MS = 600L
    }
}
