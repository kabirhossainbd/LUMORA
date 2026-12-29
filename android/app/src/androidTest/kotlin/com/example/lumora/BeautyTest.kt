package com.example.lumora

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.SurfaceTexture
import android.media.ImageReader
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.lumora.camera.BeautySettings
import com.example.lumora.camera.FaceTracker
import com.example.lumora.camera.GlPreviewRenderer
import com.example.lumora.camera.PhotoEffects
import com.example.lumora.camera.PhotoLook
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Runs the face search and every face feature on a drawn portrait. */
@RunWith(AndroidJUnit4::class)
class BeautyTest {
    private val dir = InstrumentationRegistry.getInstrumentation().targetContext.filesDir

    @Test
    fun findsTheFaceAndItsParts() {
        val face = FaceTracker.findInPhoto(portrait()).single()
        val mouthY = face.outerLips.map { it.y }.average()
        Log.i("BeautyTest", "eyes ${face.eyeLeft[0]} ${face.eyeRight[0]} mouth $mouthY chin ${face.chin}")
        assertEquals(EYE_Y / HEIGHT.toFloat(), face.eyeLeft.map { it.y }.average().toFloat(), 0.03f)
        assertEquals(MOUTH_Y / HEIGHT.toFloat(), mouthY.toFloat(), 0.03f)
        assertTrue(face.eyeLeft[0].x < 0.5f && face.eyeRight[0].x > 0.5f)
    }

    @Test
    fun photoFaceIsRightWhateverCameBefore() {
        val portrait = portrait()
        val corner = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.GRAY)
            Canvas(this).drawBitmap(Bitmap.createScaledBitmap(portrait, 432, 576, true), 640f, 850f, null)
        }
        repeat(4) {
            FaceTracker.findInPhoto(corner)
            val face = FaceTracker.findInPhoto(portrait).single()
            assertEquals(0.5f, face.chin.x, 0.03f)
            assertEquals(MOUTH_Y / HEIGHT.toFloat(), face.outerLips.map { it.y }.average().toFloat(), 0.03f)
        }
    }

    @Test
    fun makeupLandsOnTheLipsOnly() {
        val before = portrait()
        val after = look(BeautySettings(lipstick = 1f, lipColor = Color.rgb(200, 20, 60)))
        val lips = after.getPixel(WIDTH / 2, MOUTH_Y + 22)
        val old = before.getPixel(WIDTH / 2, MOUTH_Y + 22)
        assertTrue("lips ${Integer.toHexString(old)} -> ${Integer.toHexString(lips)}",
            Color.red(lips) - Color.green(lips) > Color.red(old) - Color.green(old) + 30)
        for ((x, y) in listOf(WIDTH / 2 to 500, 330 to 950, 60 to 60, WIDTH / 2 to MOUTH_Y + 150)) {
            assertEquals("$x,$y", before.getPixel(x, y), after.getPixel(x, y), 4)
        }
    }

    @Test
    fun reshapingMovesTheFaceAndLeavesTheBackground() {
        val before = portrait()
        val slim = look(BeautySettings(slim = 1f, jaw = 1f))
        val y = 1080
        assertTrue("narrower: ${faceWidth(before, y)} -> ${faceWidth(slim, y)}",
            faceWidth(slim, y) < faceWidth(before, y) * 0.95f)
        val eyes = look(BeautySettings(eyes = 1f))
        assertTrue(darkPixels(eyes) > darkPixels(before) * 1.1f)
        for (picture in listOf(slim, eyes)) {
            assertEquals(before.getPixel(20, 20), picture.getPixel(20, 20), 3)
            assertEquals(before.getPixel(WIDTH - 20, HEIGHT - 20), picture.getPixel(WIDTH - 20, HEIGHT - 20), 3)
        }
    }

    @Test
    fun spotsAndDarkCirclesGoAndOutlinesStay() {
        val before = portrait()
        val spot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(170, 95, 80) }
        Canvas(before).drawCircle(540f, 480f, 6f, spot)
        fun with(settings: BeautySettings) =
            PhotoEffects.apply(before.copy(Bitmap.Config.ARGB_8888, true), PhotoLook(beauty = settings))
        val clean = with(BeautySettings(acne = 1f))
        val left = Color.green(clean.getPixel(500, 480)) - Color.green(clean.getPixel(540, 480))
        assertTrue("spot still $left darker", left < 25)
        val rested = with(BeautySettings(darkCircles = 1f))
        assertTrue(Color.green(rested.getPixel(428, 668)) > Color.green(before.getPixel(428, 668)))
        // The outline of the face against the hair keeps its contrast under full smoothing.
        val smooth = with(BeautySettings(smooth = 1f))
        fun step(b: Bitmap) = Color.red(b.getPixel(540, 345)) - Color.red(b.getPixel(540, 318))
        assertTrue("${step(before)} -> ${step(smooth)}", step(smooth) > step(before) * 0.85f)
        for (picture in listOf(clean, rested, smooth)) {
            assertEquals(before.getPixel(60, 60), picture.getPixel(60, 60), 3)
        }
    }

    @Test
    fun everythingTogether() {
        val all = BeautySettings(
            smooth = 0.7f, bright = 0.4f, slim = 0.6f, jaw = 0.5f, chin = 0.4f, eyes = 0.6f, nose = 0.6f,
            lips = 0.4f, lipstick = 0.8f, blush = 0.7f, shadow = 0.7f, liner = 0.8f, brows = 0.6f,
            eyeLight = 0.6f, lipColor = Color.rgb(196, 32, 64), blushColor = Color.rgb(240, 110, 120),
            shadowColor = Color.rgb(150, 80, 90), acne = 0.8f, rosy = 0.3f, clarity = 0.4f, sharpen = 0.4f,
            contour = 0.6f, teeth = 0.8f, darkCircles = 0.7f, wrinkles = 0.6f,
        )
        save(portrait(), "beauty_before")
        save(look(all), "beauty_after")
    }

    /** The same path as the live camera: a video surface in, a recording and a preview out. */
    @Test
    fun livePictureGetsMakeupAndFrame() {
        val preview = SurfaceTexture(0).apply { detachFromGLContext() }
        val renderer = GlPreviewRenderer(preview, WIDTH, HEIGHT, WIDTH, HEIGHT, screenWidth = 720)
        val reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 3)
        var visible = false
        renderer.onFaceVisible = { visible = it }
        try {
            val input = renderer.initializeAndGetInputSurface()
            assertTrue(renderer.attachRecordingSurface(reader.surface, WIDTH, HEIGHT, false) { it })
            renderer.setBeauty(BeautySettings(lipstick = 1f, slim = 1f, lipColor = Color.rgb(200, 20, 60)))
            val frame = Bitmap.createBitmap(90, 120, Bitmap.Config.ARGB_8888)
            Canvas(frame).drawRect(0f, 0f, 90f, 10f, Paint().apply { color = Color.BLUE })
            renderer.setFrame(frame)
            val portrait = portrait()
            var last: Bitmap? = null
            repeat(60) {
                val canvas = input.lockCanvas(null)
                canvas.drawBitmap(portrait, 0f, 0f, null)
                input.unlockCanvasAndPost(canvas)
                Thread.sleep(50)
                reader.acquireLatestImage()?.use { image ->
                    val plane = image.planes[0]
                    last = Bitmap.createBitmap(plane.rowStride / 4, HEIGHT, Bitmap.Config.ARGB_8888)
                        .apply { copyPixelsFromBuffer(plane.buffer) }
                }
            }
            val picture = last!!
            save(picture, "beauty_live")
            assertTrue("face found", visible)
            val lips = picture.getPixel(WIDTH / 2, MOUTH_Y + 22)
            val old = portrait.getPixel(WIDTH / 2, MOUTH_Y + 22)
            assertTrue("lips ${Integer.toHexString(old)} -> ${Integer.toHexString(lips)}",
                Color.red(lips) - Color.green(lips) > Color.red(old) - Color.green(old) + 30)
            assertTrue(faceWidth(picture, 1080) < faceWidth(portrait, 1080) * 0.97f)
            assertTrue("frame on top", Color.blue(picture.getPixel(WIDTH / 2, 40)) > 200)
        } finally {
            renderer.release()
            reader.close()
        }
    }

    /** Lipstick has to sit on the lips in every single picture, not only once the head rests. */
    @Test
    fun makeupStaysOnAMovingFace() {
        val preview = SurfaceTexture(0).apply { detachFromGLContext() }
        val renderer = GlPreviewRenderer(preview, WIDTH, HEIGHT, WIDTH, HEIGHT, screenWidth = 720)
        val reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 3)
        val far = mutableListOf<Float>()
        try {
            val input = renderer.initializeAndGetInputSurface()
            assertTrue(renderer.attachRecordingSurface(reader.surface, WIDTH, HEIGHT, false) { it })
            renderer.setBeauty(BeautySettings(lipstick = 1f, lipColor = Color.rgb(200, 20, 60)))
            // The green mark moves with the face, so every picture tells where the lips are.
            val mark = Paint().apply { color = Color.GREEN }
            val portrait = portrait().also { Canvas(it).drawRect(500f, 60f, 580f, 100f, mark) }
            repeat(110) { n ->
                val t = maxOf(0, n - 30)
                val canvas = input.lockCanvas(null)
                canvas.drawColor(Color.rgb(150, 170, 185))
                canvas.translate(170f * sin(t * 0.22f), 45f * sin(t * 0.13f))
                canvas.drawBitmap(portrait, 0f, 0f, null)
                input.unlockCanvasAndPost(canvas)
                Thread.sleep(42)
                reader.acquireLatestImage()?.use { image ->
                    val plane = image.planes[0]
                    val picture = Bitmap.createBitmap(plane.rowStride / 4, HEIGHT, Bitmap.Config.ARGB_8888)
                        .apply { copyPixelsFromBuffer(plane.buffer) }
                    if (n < 32) return@use
                    val at = middle(picture, 0, 190) { r, g, b -> g > 200 && r < 90 && b < 90 }
                    val lips = middle(picture, 760, 1200) { r, g, _ -> r - g > 105 }
                    if (n == 60) save(picture, "beauty_moving")
                    far += if (at == null || lips == null) 999f else abs(lips - at)
                }
            }
        } finally {
            renderer.release()
            reader.close()
        }
        val sorted = far.sorted()
        val report = "${far.size} pictures, typical ${sorted[sorted.size / 2]} px, " +
            "9 of 10 below ${sorted[sorted.size * 9 / 10]} px, worst ${sorted.last()} px"
        Log.i("BeautyTest", "moving: $report")
        assertTrue(report, far.size > 40 && sorted[sorted.size * 9 / 10] < 12f && sorted.last() < 30f)
    }

    /** Turning the head moves the mouth differently from the eyes; the lipstick has to follow. */
    @Test
    fun makeupStaysOnATurningFace() = followTurning("turning", dim = false)

    /** A dark room: little light and a lot of noise. */
    @Test
    fun makeupStaysOnATurningFaceInTheDark() = followTurning("turning in the dark", dim = true)

    private fun followTurning(name: String, dim: Boolean) {
        val random = java.util.Random(7)
        val noise = List(if (dim) 5 else 0) {
            val dots = IntArray(360 * 480) { Color.argb(random.nextInt(60), 128 * random.nextInt(2), 128 * random.nextInt(2), 128 * random.nextInt(2)) }
            Bitmap.createBitmap(dots, 360, 480, Bitmap.Config.ARGB_8888)
        }
        val preview = SurfaceTexture(0).apply { detachFromGLContext() }
        val renderer = GlPreviewRenderer(preview, WIDTH, HEIGHT, WIDTH, HEIGHT, screenWidth = 720)
        val reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 3)
        val far = mutableListOf<Float>()
        val rest = mutableListOf<Pair<Float, Float>>()
        try {
            val input = renderer.initializeAndGetInputSurface()
            assertTrue(renderer.attachRecordingSurface(reader.surface, WIDTH, HEIGHT, false) { it })
            renderer.setBeauty(BeautySettings(lipstick = 1f, blush = 1f, blushColor = Color.rgb(240, 110, 120), lipColor = Color.rgb(200, 20, 60)))
            // The time of each picture comes back in a row of black and white squares.
            val portrait = portrait()
            val ink = Paint()
            val mesh = FloatArray((MESH + 1) * (MESH + 1) * 2)
            repeat(120) { n ->
                val turn = turn(n)
                for (row in 0..MESH) for (column in 0..MESH) {
                    val (x, y) = turned(WIDTH * column / MESH.toFloat(), HEIGHT * row / MESH.toFloat(), turn)
                    mesh[(row * (MESH + 1) + column) * 2] = x
                    mesh[(row * (MESH + 1) + column) * 2 + 1] = y
                }
                val canvas = input.lockCanvas(null)
                canvas.drawBitmapMesh(portrait, MESH, MESH, mesh, 0, null, 0, null)
                if (dim) {
                    canvas.drawColor(Color.argb(185, 0, 0, 0))
                    canvas.drawBitmap(noise[n % noise.size], null, Rect(0, 0, WIDTH, HEIGHT), null)
                }
                for (bit in 0 until 7) {
                    ink.color = if (n shr bit and 1 == 1) Color.WHITE else Color.BLACK
                    canvas.drawRect(100f + bit * 40, 40f, 140f + bit * 40, 80f, ink)
                }
                input.unlockCanvasAndPost(canvas)
                Thread.sleep(42)
                reader.acquireLatestImage()?.use { image ->
                    val plane = image.planes[0]
                    val picture = Bitmap.createBitmap(plane.rowStride / 4, HEIGHT, Bitmap.Config.ARGB_8888)
                        .apply { copyPixelsFromBuffer(plane.buffer) }
                    val shown = (0 until 7).sumOf {
                        if (Color.green(picture.getPixel(120 + it * 40, 60)) > 128) 1 shl it else 0
                    }
                    if (shown < 18) return@use
                    val lips = lipstick(picture)
                    if (shown < 30) {
                        lips?.let { rest += it }
                        return@use
                    }
                    val home = rest.sortedBy { it.first }[rest.size / 2]
                    val (x, y) = turned(home.first, home.second, turn(shown))
                    if (shown == 37 || shown == 52) save(picture, "beauty_${if (dim) "dark" else "turning"}_$shown")
                    far += lips?.let { hypot(it.first - x, it.second - y) } ?: 999f
                }
            }
        } finally {
            renderer.release()
            reader.close()
        }
        val sorted = far.sorted()
        val report = "${far.size} pictures, typical ${sorted[sorted.size / 2]} px, " +
            "9 of 10 below ${sorted[sorted.size * 9 / 10]} px, worst ${sorted.last()} px"
        Log.i("BeautyTest", "$name: $report")
        assertTrue(report, far.size > 40 && sorted[sorted.size * 9 / 10] < 12f && sorted.last() < 25f)
    }

    /** Sideways and up and down, in radians. */
    private fun turn(n: Int): Pair<Float, Float> {
        val t = maxOf(0, n - 30)
        return 0.42f * sin(t * 0.2f) to 0.28f * sin(t * 0.13f)
    }

    /** Where a point of the portrait goes when the head, an egg of 330 x 480, turns. */
    private fun turned(x: Float, y: Float, turn: Pair<Float, Float>): Pair<Float, Float> {
        val dx = x - 540f
        val dy = y - 745f
        val out = 1f - (dx / 330f) * (dx / 330f) - (dy / 480f) * (dy / 480f)
        if (out <= 0f) return x to y
        val depth = 330f * sqrt(out)
        // The rim stays, so the background is not torn.
        return 540f + dx * (1 - out + out * cos(turn.first)) + depth * sin(turn.first) to
            745f + dy * (1 - out + out * cos(turn.second)) + depth * sin(turn.second)
    }

    /** The middle of everything painted with lipstick. */
    private fun lipstick(picture: Bitmap): Pair<Float, Float>? {
        val row = IntArray(picture.width)
        var sumX = 0L
        var sumY = 0L
        var count = 0
        for (y in 760 until 1240 step 3) {
            picture.getPixels(row, 0, picture.width, 0, y, picture.width, 1)
            for (x in 200 until 880 step 2) {
                val red = Color.red(row[x])
                if (red > 45 && Color.green(row[x]) < red * 0.33f) {
                    sumX += x
                    sumY += y
                    count++
                }
            }
        }
        return if (count < 20) null else sumX.toFloat() / count to sumY.toFloat() / count
    }

    /** Lines beside the face may bend a little, but less than the face and without smearing. */
    @Test
    fun reshapingKeepsTheBackgroundCalm() {
        val before = portrait()
        val ink = Paint().apply { color = Color.WHITE }
        val lines = (0 until 9).map { 830 + it * 24 }
        lines.forEach { Canvas(before).drawRect(it - 3f, 0f, it + 3f, 1200f, ink) }
        val settings = BeautySettings(slim = 1f, jaw = 1f, chin = 1f)
        val after = PhotoEffects.apply(before.copy(Bitmap.Config.ARGB_8888, true), PhotoLook(beauty = settings))
        save(after, "beauty_lines")
        var moved = 0f
        var stretched = 0f
        for (y in 760..1100 step 20) {
            // The middle of each bright line, in order.
            val at = mutableListOf<Float>()
            var x = 700
            while (x < WIDTH) {
                val from = x
                while (x < WIDTH && Color.red(after.getPixel(x, y)) > 215 && Color.blue(after.getPixel(x, y)) > 215) x++
                if (x - from >= 3) at += (from + x - 1) / 2f
                x++
            }
            assertEquals("lines at $y: $at", lines.size, at.size)
            moved = maxOf(moved, at.zip(lines) { a, b -> abs(a - b) }.max())
            stretched = maxOf(stretched, at.zipWithNext { a, b -> b - a }.max() / 24f)
        }
        val face = (faceWidth(before, 1040) - faceWidth(after, 1040)) / 2f
        val report = "background moved $moved px, stretched $stretched times; face narrower by $face px a side"
        Log.i("BeautyTest", report)
        assertTrue(report, moved < face && stretched < 1.45f && face > 25f)
    }

    private fun middle(picture: Bitmap, top: Int, bottom: Int, matches: (Int, Int, Int) -> Boolean): Float? {
        val row = IntArray(picture.width)
        var sum = 0L
        var count = 0
        for (y in top until bottom step 4) {
            picture.getPixels(row, 0, picture.width, 0, y, picture.width, 1)
            for (x in 0 until WIDTH step 2) {
                val c = row[x]
                if (matches(Color.red(c), Color.green(c), Color.blue(c))) {
                    sum += x
                    count++
                }
            }
        }
        return if (count < 20) null else sum.toFloat() / count
    }

    @Test
    fun noFaceMeansNoChange() {
        val wall = Bitmap.createBitmap(600, 800, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.GRAY) }
        val out = PhotoEffects.apply(
            wall.copy(Bitmap.Config.ARGB_8888, true), PhotoLook(beauty = BeautySettings(slim = 1f, lipstick = 1f)),
        )
        assertEquals(wall.getPixel(300, 400), out.getPixel(300, 400), 1)
    }

    private fun look(settings: BeautySettings) =
        PhotoEffects.apply(portrait(), PhotoLook(beauty = settings))

    private fun save(bitmap: Bitmap, name: String) = FileOutputStream(File(dir, "$name.png")).use {
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
    }

    private fun assertEquals(expected: Int, actual: Int, tolerance: Int) = assertEquals("", expected, actual, tolerance)

    private fun assertEquals(what: String, expected: Int, actual: Int, tolerance: Int) {
        val far = listOf(16, 8, 0).maxOf { Math.abs((expected shr it and 255) - (actual shr it and 255)) }
        assertTrue("$what ${Integer.toHexString(expected)} -> ${Integer.toHexString(actual)}", far <= tolerance)
    }

    private fun faceWidth(bitmap: Bitmap, y: Int) = (0 until WIDTH).count {
        val c = bitmap.getPixel(it, y)
        Color.red(c) - Color.blue(c) > 25
    }

    private fun darkPixels(bitmap: Bitmap): Int {
        var n = 0
        for (y in EYE_Y - 70..EYE_Y + 70) for (x in 330..750) if (Color.red(bitmap.getPixel(x, y)) < 60) n++
        return n
    }

    companion object {
        const val WIDTH = 1080
        const val HEIGHT = 1440
        const val EYE_Y = 640
        const val MOUTH_Y = 960
        const val MESH = 48

        fun portrait(): Bitmap {
            val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
            val c = Canvas(bitmap)
            c.drawColor(Color.rgb(150, 170, 185))
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            fun soft(blur: Float) = BlurMaskFilter(blur, BlurMaskFilter.Blur.NORMAL)
            val mid = WIDTH / 2f
            // Hair, neck and shoulders.
            p.color = Color.rgb(45, 30, 25)
            c.drawOval(mid - 330, 230f, mid + 330, 1050f, p)
            p.shader = LinearGradient(0f, 1050f, 0f, 1300f, Color.rgb(150, 100, 78), Color.rgb(205, 150, 122), Shader.TileMode.CLAMP)
            c.drawRect(mid - 115, 1000f, mid + 115, 1320f, p)
            p.shader = null
            p.color = Color.rgb(60, 75, 110)
            c.drawOval(mid - 480, 1260f, mid + 480, 1800f, p)
            // Face, lit from the front.
            val face = Path().apply {
                moveTo(mid, 330f)
                cubicTo(mid + 220, 330f, mid + 280, 520f, mid + 262, 720f)
                cubicTo(mid + 250, 930f, mid + 130, 1150f, mid, 1160f)
                cubicTo(mid - 130, 1150f, mid - 250, 930f, mid - 262, 720f)
                cubicTo(mid - 280, 520f, mid - 220, 330f, mid, 330f)
            }
            p.shader = RadialGradient(
                mid, 700f, 480f,
                intArrayOf(Color.rgb(238, 190, 160), Color.rgb(222, 168, 138), Color.rgb(170, 115, 90)),
                floatArrayOf(0f, 0.55f, 1f), Shader.TileMode.CLAMP,
            )
            c.drawPath(face, p)
            p.shader = null
            for (side in listOf(-1f, 1f)) {
                val x = mid + side * 112
                // Socket, brow, eye white, iris, pupil, upper lid.
                p.maskFilter = soft(22f)
                p.color = Color.argb(90, 110, 60, 45)
                c.drawOval(x - 75, EYE_Y - 62f, x + 75, EYE_Y + 30f, p)
                p.maskFilter = soft(5f)
                p.color = Color.rgb(70, 45, 35)
                val brow = Path().apply {
                    moveTo(x - side * 72, EYE_Y - 74f)
                    quadTo(x + side * 10, EYE_Y - 118f, x + side * 88, EYE_Y - 72f)
                    quadTo(x + side * 10, EYE_Y - 94f, x - side * 72, EYE_Y - 54f)
                    close()
                }
                c.drawPath(brow, p)
                p.maskFilter = soft(1.5f)
                val eye = Path().apply {
                    moveTo(x - 58, EYE_Y + 6f)
                    quadTo(x, EYE_Y - 46f, x + 58, EYE_Y + 4f)
                    quadTo(x, EYE_Y + 34f, x - 58, EYE_Y + 6f)
                    close()
                }
                p.color = Color.rgb(240, 236, 232)
                c.drawPath(eye, p)
                c.save()
                c.clipPath(eye)
                p.color = Color.rgb(85, 55, 35)
                c.drawCircle(x, EYE_Y - 4f, 25f, p)
                p.color = Color.rgb(12, 10, 10)
                c.drawCircle(x, EYE_Y - 4f, 12f, p)
                p.color = Color.WHITE
                c.drawCircle(x + 8, EYE_Y - 12f, 4f, p)
                c.restore()
                p.style = Paint.Style.STROKE
                p.strokeWidth = 6f
                p.color = Color.rgb(50, 30, 25)
                c.drawPath(Path().apply {
                    moveTo(x - 60, EYE_Y + 6f)
                    quadTo(x, EYE_Y - 48f, x + 60, EYE_Y + 4f)
                }, p)
                p.style = Paint.Style.FILL
                // Side of the nose and nostril.
                p.maskFilter = soft(14f)
                p.color = Color.argb(95, 130, 75, 55)
                c.drawOval(mid + side * 34 - 12, 660f, mid + side * 34 + 12, 830f, p)
                c.drawOval(mid + side * 52 - 16, 815f, mid + side * 52 + 16, 860f, p)
                p.maskFilter = soft(4f)
                p.color = Color.rgb(100, 50, 40)
                c.drawOval(mid + side * 24 - 13, 852f, mid + side * 24 + 13, 866f, p)
            }
            p.maskFilter = soft(16f)
            p.color = Color.argb(110, 255, 230, 210)
            c.drawOval(mid - 12, 660f, mid + 12, 840f, p)
            // Lips.
            p.maskFilter = soft(3f)
            p.color = Color.rgb(188, 105, 100)
            c.drawPath(Path().apply {
                moveTo(mid - 92, MOUTH_Y.toFloat())
                quadTo(mid - 40, MOUTH_Y - 34f, mid, MOUTH_Y - 20f)
                quadTo(mid + 40, MOUTH_Y - 34f, mid + 92, MOUTH_Y.toFloat())
                quadTo(mid, MOUTH_Y + 72f, mid - 92, MOUTH_Y.toFloat())
            }, p)
            p.style = Paint.Style.STROKE
            p.strokeWidth = 5f
            p.color = Color.rgb(95, 40, 40)
            c.drawPath(Path().apply {
                moveTo(mid - 88, MOUTH_Y.toFloat())
                quadTo(mid, MOUTH_Y + 12f, mid + 88, MOUTH_Y.toFloat())
            }, p)
            return bitmap
        }
    }
}
