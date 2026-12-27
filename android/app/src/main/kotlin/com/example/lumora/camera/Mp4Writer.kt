package com.example.lumora.camera

import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer

/**
 * Thread-safe MediaMuxer wrapper. Samples encoded before both tracks are known are
 * held back rather than discarded, so the file always begins with its first keyframe.
 */
class Mp4Writer(file: File, orientationHint: Int) {
    private class Pending(val video: Boolean, val data: ByteBuffer, val info: MediaCodec.BufferInfo)

    private val muxer = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        .apply { setOrientationHint(orientationHint) }
    private val pending = ArrayDeque<Pending>()
    private var videoTrack = -1
    private var audioTrack = -1
    private var audioExpected = true
    private var started = false
    private var finished = false
    private var videoSamples = 0

    var failure: Throwable? = null
        private set

    @Synchronized
    fun addTrack(video: Boolean, format: MediaFormat) = guarded {
        if (started) return@guarded
        if (video) videoTrack = muxer.addTrack(format) else audioTrack = muxer.addTrack(format)
        startIfReady()
    }

    /** Lets a recording continue as video-only if the microphone fails before the file starts. */
    @Synchronized
    fun audioUnavailable() = guarded {
        audioExpected = false
        startIfReady()
    }

    @Synchronized
    fun write(video: Boolean, data: ByteBuffer, info: MediaCodec.BufferInfo) = guarded {
        data.position(info.offset)
        data.limit(info.offset + info.size)
        if (started) {
            writeNow(video, data, info)
        } else {
            val copy = ByteBuffer.allocateDirect(info.size).put(data).apply { flip() }
            val copyInfo = MediaCodec.BufferInfo()
                .apply { set(0, info.size, info.presentationTimeUs, info.flags) }
            pending.add(Pending(video, copy, copyInfo))
        }
    }

    /** Finalizes the file. Returns true if it holds playable video. */
    @Synchronized
    fun finish(): Boolean {
        audioUnavailable()
        finished = true
        val stopped = started && runCatching { muxer.stop() }
            .onFailure { if (failure == null) failure = it }
            .isSuccess
        runCatching { muxer.release() }
        return stopped && videoSamples > 0
    }

    private fun startIfReady() {
        if (started || videoTrack < 0 || (audioExpected && audioTrack < 0)) return
        muxer.start()
        started = true
        while (pending.isNotEmpty()) {
            pending.removeFirst().let { writeNow(it.video, it.data, it.info) }
        }
    }

    private fun writeNow(video: Boolean, data: ByteBuffer, info: MediaCodec.BufferInfo) {
        val track = if (video) videoTrack else audioTrack
        if (track < 0) return
        muxer.writeSampleData(track, data, info)
        if (video) videoSamples++
    }

    private inline fun guarded(block: () -> Unit) {
        if (failure != null || finished) return
        try {
            block()
        } catch (err: Throwable) {
            failure = err
        }
    }
}
