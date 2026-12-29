package com.example.lumora

import android.util.Range
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.example.lumora.camera.PreviewFrameRate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PreviewFrameRateTest {
    /** What a mid-range phone reports. */
    private val ranges = listOf(10 to 10, 15 to 15, 15 to 20, 20 to 20, 24 to 24, 5 to 30, 30 to 30)
        .map { Range(it.first, it.second) }

    /** Feeds settings measured on that phone, by frame rate, and returns the rates it went through. */
    private fun run(rate: PreviewFrameRate, frames: Int, scene: Map<Int, Pair<Int, Int>>): List<Int> {
        val seen = mutableListOf(rate.current!!.upper)
        repeat(frames) {
            val (iso, ms) = scene.getValue(rate.current!!.upper)
            if (rate.onPicture(iso, ms * 1_000_000L)) seen += rate.current!!.upper
        }
        return seen
    }

    @Test
    fun picksUsefulSteps() {
        assertEquals(listOf(30, 24, 20), PreviewFrameRate(ranges).steps.map { it.upper })
        val variable = PreviewFrameRate(listOf(Range(7, 30), Range(15, 30), Range(30, 30)))
        assertEquals(listOf(Range(30, 30), Range(15, 30)), variable.steps)
        assertNull(PreviewFrameRate(emptyList()).current)
        assertEquals(false, PreviewFrameRate(emptyList()).onPicture(100, 1))
    }

    @Test
    fun aDimRoomStaysAtTwentyFour() {
        // Slowing down brings hardly more light there, and 30 would be five times darker.
        val room = mapOf(30 to (231 to 30), 24 to (850 to 40), 20 to (862 to 50))
        assertEquals(listOf(24, 20), run(PreviewFrameRate(ranges), 40, room))
        val rate = PreviewFrameRate(ranges)
        val seen = run(rate, 600, room.mapValues { (fps, v) -> if (fps == 20) 690 to 50 else v })
        assertEquals(listOf(24, 20, 24), seen)
    }

    @Test
    fun brightLightGetsThirtyAndTheDarkGetsTwenty() {
        val rate = PreviewFrameRate(ranges)
        assertEquals(listOf(24, 30), run(rate, 300, mapOf(24 to (100 to 10), 30 to (100 to 10))))
        val night = mapOf(30 to (231 to 30), 24 to (900 to 40), 20 to (1700 to 50))
        assertEquals(listOf(30, 24, 20), run(rate, 600, night))
        assertEquals(
            listOf(20, 24, 30), run(rate, 300, mapOf(20 to (100 to 10), 24 to (100 to 10), 30 to (100 to 10))),
        )
    }
}
