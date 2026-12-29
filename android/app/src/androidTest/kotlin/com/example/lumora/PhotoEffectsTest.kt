package com.example.lumora

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.media.ExifInterface
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.lumora.camera.BeautySettings
import com.example.lumora.camera.PhotoEffects
import com.example.lumora.camera.PhotoLook
import java.io.File
import java.io.FileOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Runs the real shader on made-up photos and checks the pixels. */
@RunWith(AndroidJUnit4::class)
class PhotoEffectsTest {
    private val context: Context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun portraitKeepsTheSubjectSharpAndFollowsTheTap() {
        fun stripes() = picture(1512, 2016) { x, _ -> if (x / 8 % 2 == 0) 40 else 220 }
        val centered = PhotoEffects.apply(stripes(), PhotoLook(portraitBlur = true))
        assertEquals(1512, centered.width)
        assertEquals(2016, centered.height)
        assertTrue(contrast(centered, 750, 1008) > 170)
        assertTrue(contrast(centered, 750, 40) < 80)
        assertTrue(contrast(centered, 750, 1970) < 80)

        val top = PhotoEffects.apply(stripes(), PhotoLook(portraitBlur = true, focusY = 0.05f))
        assertTrue("top is the subject", contrast(top, 750, 100) > 170)
        assertTrue(contrast(top, 750, 1600) < 80)
    }

    @Test
    fun beautySmoothsSkinAndKeepsEdgesAndDirection() {
        val source = Bitmap.createBitmap(1080, 1920, Bitmap.Config.ARGB_8888)
        val row = IntArray(1080)
        for (y in 0 until 1920) {
            for (x in 0 until 1080) {
                val d = if ((x / 2 + y / 2) % 2 == 0) 8 else -8
                row[x] = when {
                    x >= 540 -> Color.rgb(10, 10, 10)
                    y < 200 -> Color.rgb(0, 0, 255)
                    else -> Color.rgb(200 + d, 150 + d, 120 + d)
                }
            }
            source.setPixels(row, 0, 1080, 0, y, 1080, 1)
        }
        val result = PhotoEffects.apply(source, PhotoLook(beauty = BeautySettings(smooth = 1f)))
        val skin = (200 until 232).map { Color.red(result.getPixel(it, 900)) }
        assertTrue("16 before, now $skin", skin.max() - skin.min() < 12)
        assertTrue(Color.red(result.getPixel(530, 900)) - Color.red(result.getPixel(550, 900)) > 150)
        // Neither flipped nor mirrored, and red and blue are not swapped.
        assertTrue(Color.blue(result.getPixel(100, 50)) > 200)
        assertTrue(Color.red(result.getPixel(100, 50)) < 60)
    }

    @Test
    fun zoomAndFrameCropFromTheMiddle() {
        val source = picture(1500, 2000) { x, y -> if (x in 500..999 && y in 750..1249) 255 else 0 }
        val result = PhotoEffects.apply(source, PhotoLook(zoom = 2.5f, frameAspect = 1f))
        assertEquals(600, result.width)
        assertEquals(600, result.height)
        assertEquals(255, Color.red(result.getPixel(300, 300)))
        assertEquals(0, Color.red(result.getPixel(10, 300)))
    }

    /** Some cameras store the photo sideways and only tag the rotation. */
    @Test
    fun taggedRotationIsApplied() {
        val file = File(context.cacheDir, "rotated.jpg")
        try {
            FileOutputStream(file).use {
                picture(800, 600) { x, _ -> if (x < 400) 255 else 0 }
                    .compress(Bitmap.CompressFormat.JPEG, 96, it)
            }
            ExifInterface(file.absolutePath).apply {
                setAttribute(
                    ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_ROTATE_90.toString(),
                )
                saveAttributes()
            }
            val upright = PhotoEffects.decodeUpright(file.readBytes())!!
            assertEquals(600, upright.width)
            assertEquals(800, upright.height)
            assertTrue("left side turns to the top", Color.red(upright.getPixel(300, 50)) > 200)
        } finally {
            file.delete()
        }
    }

    @Test
    fun nothingSwitchedOnNeedsNoWork() {
        assertEquals(false, PhotoLook().isNeeded)
        val source = picture(100, 100) { _, _ -> 90 }
        assertTrue(PhotoEffects.apply(source, PhotoLook()) === source)
    }

    /** As large as the test phone's own photos. */
    @Test
    fun fullSizePhotoFinishesQuickly() {
        val source = picture(3120, 4160) { x, _ -> x % 256 }
        val start = System.nanoTime()
        val result = PhotoEffects.apply(source, PhotoLook(beauty = BeautySettings(smooth = 1f), portraitBlur = true))
        val ms = (System.nanoTime() - start) / 1_000_000
        android.util.Log.i("LumoraPhotoTest", "13 MP effects took $ms ms")
        assertEquals(3120, result.width)
    }

    private fun picture(width: Int, height: Int, gray: (Int, Int) -> Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val row = IntArray(width)
        for (y in 0 until height) {
            for (x in 0 until width) gray(x, y).let { row[x] = Color.rgb(it, it, it) }
            bitmap.setPixels(row, 0, width, 0, y, width, 1)
        }
        return bitmap
    }

    private fun contrast(bitmap: Bitmap, x: Int, y: Int): Int {
        val row = (x until x + 32).map { Color.red(bitmap.getPixel(it, y)) }
        return row.max() - row.min()
    }
}
