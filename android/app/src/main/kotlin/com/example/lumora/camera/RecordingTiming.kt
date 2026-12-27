package com.example.lumora.camera

import kotlin.math.abs

/**
 * Maps capture timestamps from both the camera and the microphone (elapsedRealtime
 * timebase, nanoseconds) onto one recording timeline that starts at the first
 * video frame and excludes paused spans.
 */
class RecordingTimeline {
    private var startNs = UNSET
    private val pauses = mutableListOf<LongArray>()

    @get:Synchronized
    val hasStarted: Boolean get() = startNs != UNSET

    @Synchronized
    fun mapVideo(captureNs: Long): Long? {
        if (startNs == UNSET) {
            if (isPausedAt(captureNs)) return null
            startNs = captureNs
        }
        return map(captureNs)
    }

    /** Returns null until the first video frame, so both tracks begin together. */
    @Synchronized
    fun mapAudio(captureNs: Long): Long? = if (startNs == UNSET) null else map(captureNs)

    @Synchronized
    fun pause(atNs: Long) {
        if (pauses.lastOrNull()?.get(1) == Long.MAX_VALUE) return
        pauses.add(longArrayOf(atNs, Long.MAX_VALUE))
    }

    @Synchronized
    fun resume(atNs: Long) {
        val open = pauses.lastOrNull() ?: return
        if (open[1] == Long.MAX_VALUE) open[1] = maxOf(atNs, open[0])
    }

    private fun isPausedAt(ns: Long) = pauses.any { ns >= it[0] && ns < it[1] }

    private fun map(captureNs: Long): Long? {
        if (captureNs < startNs || isPausedAt(captureNs)) return null
        val pausedNs = pauses
            .filter { it[1] <= captureNs }
            .sumOf { (it[1] - maxOf(it[0], startNs)).coerceAtLeast(0L) }
        return captureNs - startNs - pausedNs
    }

    private companion object {
        const val UNSET = Long.MIN_VALUE
    }
}

/**
 * Converts camera timestamps to the elapsedRealtime timebase. Devices stamp frames
 * with either elapsedRealtime or uptime, so the timebase is detected on the first frame.
 */
class CameraClock {
    private var offsetNs: Long? = null

    fun toElapsedRealtimeNs(sensorNs: Long, nowElapsedNs: Long, nowUptimeNs: Long): Long {
        val offset = offsetNs ?: run {
            val elapsedAge = abs(nowElapsedNs - sensorNs)
            val uptimeAge = abs(nowUptimeNs - sensorNs)
            when {
                minOf(elapsedAge, uptimeAge) > MAX_FRAME_AGE_NS -> nowElapsedNs - sensorNs
                elapsedAge <= uptimeAge -> 0L
                else -> nowElapsedNs - nowUptimeNs
            }.also { offsetNs = it }
        }
        return sensorNs + offset
    }

    private companion object {
        const val MAX_FRAME_AGE_NS = 1_000_000_000L
    }
}

/**
 * Produces jitter-free start times for consecutive PCM chunks. Sample count drives
 * the clock; measured hardware time slowly corrects drift between the microphone
 * and system clocks, and large gaps are followed immediately.
 */
class AudioClock(private val sampleRate: Int) {
    private var nextNs: Long? = null

    fun chunkStartNs(measuredStartNs: Long, frames: Int): Long {
        val expected = nextNs
        val start = when {
            expected == null -> measuredStartNs
            abs(measuredStartNs - expected) > MAX_DRIFT_NS -> measuredStartNs
            else -> expected + (measuredStartNs - expected) / DRIFT_DIVISOR
        }
        nextNs = start + frames * 1_000_000_000L / sampleRate
        return start
    }

    private companion object {
        const val MAX_DRIFT_NS = 100_000_000L
        const val DRIFT_DIVISOR = 64
    }
}

/** Measures the frame rate actually delivered by the camera while recording. */
class FrameRateMeter(targetFps: Int) {
    private val intervalNs = 1_000_000_000.0 / targetFps
    private var firstNs = -1L
    private var lastNs = -1L

    var frames = 0
        private set
    var dropped = 0
        private set

    @Synchronized
    fun onFrame(ptsNs: Long) {
        if (lastNs >= 0) {
            val missed = Math.round((ptsNs - lastNs) / intervalNs).toInt() - 1
            if (missed > 0) dropped += missed
        } else {
            firstNs = ptsNs
        }
        lastNs = ptsNs
        frames++
    }

    @Synchronized
    fun averageFps(): Double =
        if (frames < 2 || lastNs <= firstNs) 0.0
        else (frames - 1) * 1_000_000_000.0 / (lastNs - firstNs)
}
