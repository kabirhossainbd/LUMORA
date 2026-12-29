package com.example.lumora

import android.graphics.Rect
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.example.lumora.camera.FocusMapper
import kotlin.math.abs
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class FocusMapperTest {
    /** A 4:3 sensor; its 16:9 picture leaves out 390 rows at the top and at the bottom. */
    private val sensor = Rect(0, 0, 4160, 3120)

    private fun tap(
        x: Float, y: Float, orientation: Int, mirrored: Boolean = false,
        zoom: Float = 1f, visible: Rect = sensor,
    ) = FocusMapper.region(x, y, visible, 1920, 1080, orientation, mirrored, zoom)

    private fun assertCenter(x: Int, y: Int, region: Rect) = assertTrue(
        "expected $x,$y but got $region",
        abs(region.centerX() - x) <= 2 && abs(region.centerY() - y) <= 2,
    )

    @Test
    fun middleStaysInTheMiddle() {
        for (orientation in listOf(0, 90, 180, 270)) {
            assertCenter(2080, 1560, tap(0.5f, 0.5f, orientation))
        }
    }

    @Test
    fun backCameraIsTurned() {
        assertCenter(1040, 1560, tap(0.5f, 0.25f, 90))
        // Left in the upright preview is the bottom of the sensor.
        assertCenter(2080, 1560 + 585, tap(0.25f, 0.5f, 90))
    }

    @Test
    fun frontCameraIsTurnedAndMirrored() {
        assertCenter(3120, 1560, tap(0.5f, 0.25f, 270, mirrored = true))
        assertCenter(2080, 1560 + 585, tap(0.25f, 0.5f, 270, mirrored = true))
    }

    @Test
    fun zoomNarrowsTheTap() {
        assertCenter(2080 - 104, 1560, tap(0.5f, 0.25f, 90, zoom = 10f))
        val crop = Rect(1040, 780, 3120, 2340)
        assertCenter(1560, 1560, tap(0.5f, 0.25f, 90, visible = crop))
    }

    @Test
    fun cornersStayInsideTheSensor() {
        for (x in listOf(0f, 1f)) for (y in listOf(0f, 1f)) for (o in listOf(0, 90, 180, 270)) {
            val region = tap(x, y, o)
            assertTrue("$region", sensor.contains(region) && region.width() > 300)
        }
    }
}
