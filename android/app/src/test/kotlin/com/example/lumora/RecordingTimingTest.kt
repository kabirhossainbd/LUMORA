package com.example.lumora

import com.example.lumora.camera.AudioClock
import com.example.lumora.camera.CameraClock
import com.example.lumora.camera.FrameRateMeter
import com.example.lumora.camera.RecordingTimeline
import com.example.lumora.camera.RecoveryBackoff
import com.example.lumora.camera.VideoProfiles
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class RecordingTimingTest {
    private val ms = 1_000_000L

    @Test
    fun bothTracksStartAtFirstVideoFrame() {
        val timeline = RecordingTimeline()
        assertNull(timeline.mapAudio(900 * ms))
        assertEquals(0L, timeline.mapVideo(1000 * ms))
        assertNull(timeline.mapAudio(990 * ms))
        assertEquals(10 * ms, timeline.mapAudio(1010 * ms))
    }

    @Test
    fun pausesAreRemovedFromBothTracksEqually() {
        val timeline = RecordingTimeline()
        timeline.mapVideo(1000 * ms)
        timeline.pause(2000 * ms)
        assertNull(timeline.mapVideo(2500 * ms))
        assertNull(timeline.mapAudio(2500 * ms))
        timeline.resume(5000 * ms)
        assertEquals(1000 * ms, timeline.mapVideo(5000 * ms))
        assertEquals(1000 * ms, timeline.mapAudio(5000 * ms))
        timeline.pause(6000 * ms)
        timeline.resume(7000 * ms)
        assertEquals(2500 * ms, timeline.mapVideo(7500 * ms))
        // Late-arriving audio from before the pause keeps its original position.
        assertEquals(900 * ms, timeline.mapAudio(1900 * ms))
    }

    @Test
    fun cameraClockDetectsUptimeTimestamps() {
        val sleep = 3_600_000 * ms
        val clock = CameraClock()
        val converted = clock.toElapsedRealtimeNs(100 * ms, sleep + 130 * ms, 130 * ms)
        assertEquals(sleep + 100 * ms, converted)
        assertEquals(
            sleep + 100 * ms,
            CameraClock().toElapsedRealtimeNs(sleep + 100 * ms, sleep + 130 * ms, 130 * ms),
        )
    }

    @Test
    fun audioClockSmoothsJitterAndFollowsDrift() {
        val clock = AudioClock(48_000)
        val frames = 1024
        var last = Long.MIN_VALUE
        var worst = 0L
        for (i in 0 until 50_000) {
            // Microphone clock running 100ppm slow, with +-8ms of read jitter.
            val ideal = (i * frames * 1_000_000_000L / 48_000 * 1.0001).toLong()
            val jitter = if (i == 0) 0L else ((i % 17) - 8) * ms
            val pts = clock.chunkStartNs(ideal + jitter, frames)
            assertTrue(pts > last)
            last = pts
            worst = maxOf(worst, abs(pts - ideal))
        }
        assertTrue("worst error ${worst / ms}ms", worst < 5 * ms)
    }

    @Test
    fun meterReportsRealRateAndDrops() {
        val meter = FrameRateMeter(30)
        val interval = 1_000_000_000L / 30
        listOf(0, 1, 2, 4, 5).forEach { meter.onFrame(it * interval) }
        assertEquals(1, meter.dropped)
        assertEquals(24.0, meter.averageFps(), 0.01)
    }

    @Test
    fun fpsRangePrefersTheSteadiestExactMatch() {
        val ranges = listOf(15 to 30, 30 to 30, 7 to 30, 60 to 60)
        assertEquals(1, VideoProfiles.pickRange(ranges, 30))
        assertEquals(3, VideoProfiles.pickRange(ranges, 60))
        assertEquals(-1, VideoProfiles.pickRange(ranges, 24))
    }

    @Test
    fun minFrameDurationGatesHighRates() {
        assertTrue(VideoProfiles.durationAllows(16_666_666, 60))
        assertFalse(VideoProfiles.durationAllows(33_333_333, 60))
        assertFalse(VideoProfiles.durationAllows(0, 60))
        assertTrue(VideoProfiles.durationAllows(0, 30))
    }

    @Test
    fun recoveryWaitsLongerThenGivesUp() {
        val delays = generateSequence(0) { it + 1 }.map(RecoveryBackoff::delayMs)
            .takeWhile { it != null }.map { it!! }.toList()
        assertEquals(listOf(300L, 600L, 1200L, 2000L), delays.take(4))
        assertTrue(delays.size in 10..30 && delays.all { it <= 2000 })
    }
}
