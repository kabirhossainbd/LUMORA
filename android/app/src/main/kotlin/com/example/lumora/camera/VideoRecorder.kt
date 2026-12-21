package com.example.lumora.camera

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaRecorder
import android.os.SystemClock
import android.view.Surface
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Hardware-accelerated H.264 + AAC video recorder using MediaCodec and MediaMuxer
 * with monotonic microsecond timestamps for A/V synchronization.
 */
class VideoRecorder(
    private val context: Context,
    private val width: Int,
    private val height: Int,
    private val fps: Int = 30,
    private val bitrate: Int = 16_000_000,
    private val useHevc: Boolean = false,
    initialMuted: Boolean = false,
    private val onAudioLevel: ((Float) -> Unit)? = null,
) {
    @Volatile
    var isMuted: Boolean = initialMuted

    @Volatile
    private var isPaused: Boolean = false
    private var pauseStartMs: Long = 0L
    @Volatile
    private var totalPausedMs: Long = 0L
    private var videoCodec: MediaCodec? = null
    private var audioCodec: MediaCodec? = null
    private var audioRecord: AudioRecord? = null
    private var muxer: MediaMuxer? = null
    private var outputFile: File? = null

    private var videoTrackIndex = -1
    private var audioTrackIndex = -1
    private var muxerStarted = false
    private val muxerLock = Any()

    private val isRecording = AtomicBoolean(false)
    private var startTimeMs = 0L
    private var videoDrainThread: Thread? = null
    private var audioThread: Thread? = null

    var inputSurface: Surface? = null
        private set

    @SuppressLint("MissingPermission")
    fun start(): Surface {
        val outFile = File(context.filesDir, "lumora_vid_${System.currentTimeMillis()}.mp4")
        outputFile = outFile
        File(context.filesDir, LOCK_FILE_NAME).writeText(outFile.absolutePath)

        val mime = if (useHevc) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
        val videoFormat = MediaFormat.createVideoFormat(mime, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val vCodec = MediaCodec.createEncoderByType(mime).apply {
            configure(videoFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        }
        val surface = vCodec.createInputSurface()
        vCodec.start()
        videoCodec = vCodec
        inputSurface = surface

        val sampleRate = 48_000
        val channelConfig = AudioFormat.CHANNEL_IN_MONO
        val minBuf = AudioRecord.getMinBufferSize(sampleRate, channelConfig, AudioFormat.ENCODING_PCM_16BIT)
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.CAMCORDER,
            sampleRate,
            channelConfig,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuf * 2, 4096),
        )
        audioRecord = recorder

        val audioFormat = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, 1).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, 128_000)
            setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
        }
        val aCodec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC).apply {
            configure(audioFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            start()
        }
        audioCodec = aCodec

        muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        videoTrackIndex = -1
        audioTrackIndex = -1
        muxerStarted = false

        isRecording.set(true)
        startTimeMs = SystemClock.elapsedRealtime()
        recorder.startRecording()

        videoDrainThread = Thread({ drainVideoLoop() }, "LumoraVideoDrain").apply { start() }
        audioThread = Thread({ audioLoop() }, "LumoraAudioLoop").apply { start() }

        return surface
    }

    fun pause() {
        if (isRecording.get() && !isPaused) {
            pauseStartMs = SystemClock.elapsedRealtime()
            isPaused = true
        }
    }

    fun resume() {
        if (isRecording.get() && isPaused) {
            totalPausedMs += (SystemClock.elapsedRealtime() - pauseStartMs).coerceAtLeast(0L)
            isPaused = false
        }
    }

    fun stop(): Pair<String, Long> {
        if (!isRecording.getAndSet(false)) {
            return (outputFile?.absolutePath ?: "") to 0L
        }
        if (isPaused) {
            totalPausedMs += (SystemClock.elapsedRealtime() - pauseStartMs).coerceAtLeast(0L)
            isPaused = false
        }
        val durationMs = (SystemClock.elapsedRealtime() - startTimeMs - totalPausedMs).coerceAtLeast(0L)

        runCatching { videoCodec?.signalEndOfInputStream() }
        runCatching { videoDrainThread?.join(2000) }
        runCatching { audioThread?.join(2000) }

        releaseResources()
        runCatching { File(context.filesDir, LOCK_FILE_NAME).delete() }
        return (outputFile?.absolutePath ?: "") to durationMs
    }

    companion object {
        const val LOCK_FILE_NAME = "lumora_active_recording.lock"
    }

    private var lastVideoPtsUs = -1L
    private var lastAudioPtsUs = -1L

    private fun drainVideoLoop() {
        val codec = videoCodec ?: return
        val info = MediaCodec.BufferInfo()
        try {
            while (isRecording.get() || info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM == 0) {
                val outIndex = codec.dequeueOutputBuffer(info, 10_000)
                if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    synchronized(muxerLock) {
                        if (videoTrackIndex == -1) {
                            videoTrackIndex = muxer?.addTrack(codec.outputFormat) ?: -1
                            maybeStartMuxerLocked()
                        }
                    }
                } else if (outIndex >= 0) {
                    val encoded = codec.getOutputBuffer(outIndex)
                    if (encoded != null && info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                        synchronized(muxerLock) {
                            if (muxerStarted && info.presentationTimeUs > lastVideoPtsUs) {
                                lastVideoPtsUs = info.presentationTimeUs
                                encoded.position(info.offset)
                                encoded.limit(info.offset + info.size)
                                muxer?.writeSampleData(videoTrackIndex, encoded, info)
                            }
                        }
                    }
                    codec.releaseOutputBuffer(outIndex, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
                } else if (!isRecording.get()) {
                    break
                }
            }
        } catch (_: Throwable) {
            // Ensure encoder drain never crashes the app on shutdown/interruption.
        }
    }

    private fun audioLoop() {
        val recorder = audioRecord ?: return
        val codec = audioCodec ?: return
        val pcmBuffer = ByteArray(2048)
        val info = MediaCodec.BufferInfo()
        var lastLevelEmitMs = 0L

        try {
            while (isRecording.get()) {
                val read = recorder.read(pcmBuffer, 0, pcmBuffer.size)
                if (read > 0) {
                    if (isPaused) {
                        onAudioLevel?.invoke(0f)
                        continue
                    }
                    if (isMuted) {
                        pcmBuffer.fill(0, 0, read)
                    }
                    val nowMs = SystemClock.elapsedRealtime()
                    if (onAudioLevel != null && nowMs - lastLevelEmitMs >= 80L) {
                        lastLevelEmitMs = nowMs
                        if (isMuted) {
                            onAudioLevel.invoke(0f)
                        } else {
                            var sumSq = 0.0
                            var samples = 0
                            var i = 0
                            while (i + 1 < read) {
                                val s = ((pcmBuffer[i + 1].toInt() shl 8) or (pcmBuffer[i].toInt() and 0xFF)).toShort().toDouble()
                                sumSq += s * s
                                samples++
                                i += 2
                            }
                            val rms = if (samples > 0) kotlin.math.sqrt(sumSq / samples) / 32768.0 else 0.0
                            val normalized = (rms * 4.2).toFloat().coerceIn(0f, 1f)
                            onAudioLevel.invoke(normalized)
                        }
                    }
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf: ByteBuffer? = codec.getInputBuffer(inIdx)
                        inBuf?.clear()
                        inBuf?.put(pcmBuffer, 0, read)
                        val ptsUs = (SystemClock.elapsedRealtimeNanos() / 1000L) - (totalPausedMs * 1000L)
                        codec.queueInputBuffer(inIdx, 0, read, ptsUs, 0)
                    }
                }

                while (true) {
                    val outIdx = codec.dequeueOutputBuffer(info, 0)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        synchronized(muxerLock) {
                            if (audioTrackIndex == -1) {
                                audioTrackIndex = muxer?.addTrack(codec.outputFormat) ?: -1
                                maybeStartMuxerLocked()
                            }
                        }
                    } else if (outIdx >= 0) {
                        val encoded = codec.getOutputBuffer(outIdx)
                        if (encoded != null && info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                            synchronized(muxerLock) {
                                if (muxerStarted && info.presentationTimeUs > lastAudioPtsUs) {
                                    lastAudioPtsUs = info.presentationTimeUs
                                    encoded.position(info.offset)
                                    encoded.limit(info.offset + info.size)
                                    muxer?.writeSampleData(audioTrackIndex, encoded, info)
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                    } else {
                        break
                    }
                }
            }
        } catch (_: Throwable) {
            // Ensure audio loop never crashes the app on shutdown/interruption.
        }
    }

    private fun maybeStartMuxerLocked() {
        if (!muxerStarted && videoTrackIndex != -1 && audioTrackIndex != -1) {
            muxer?.start()
            muxerStarted = true
        }
    }

    private fun releaseResources() {
        runCatching { audioRecord?.stop() }
        runCatching { audioRecord?.release() }
        audioRecord = null

        runCatching { videoCodec?.stop() }
        runCatching { videoCodec?.release() }
        videoCodec = null

        runCatching { audioCodec?.stop() }
        runCatching { audioCodec?.release() }
        audioCodec = null

        synchronized(muxerLock) {
            if (muxerStarted) {
                runCatching { muxer?.stop() }
            }
            runCatching { muxer?.release() }
            muxer = null
            muxerStarted = false
        }
        inputSurface?.release()
        inputSurface = null
    }
}
