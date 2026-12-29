package com.example.lumora

import android.Manifest
import android.content.Context
import android.graphics.Color
import android.graphics.Paint
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.util.Range
import android.util.Size
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.lumora.camera.Camera2Engine
import com.example.lumora.camera.EncoderChoice
import com.example.lumora.camera.GlPreviewRenderer
import com.example.lumora.camera.VideoPlan
import com.example.lumora.camera.VideoProfiles
import com.example.lumora.camera.VideoRecorder
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Records with the real camera, microphone and encoders, then inspects the MP4 files.
 * Run on a phone: ./gradlew :app:connectedDebugAndroidTest
 */
@RunWith(AndroidJUnit4::class)
class VideoRecordingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext
    private val consumers = mutableListOf<TextureConsumer>()
    private val files = mutableListOf<String>()

    @Before
    fun grantPermissions() {
        listOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO).forEach {
            instrumentation.uiAutomation.grantRuntimePermission(context.packageName, it)
        }
    }

    @After
    fun cleanUp() {
        consumers.forEach { it.release() }
        files.forEach { File(it).delete() }
    }

    @Test
    fun everyAdvertisedProfileRecordsAsPromised() {
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val problems = mutableListOf<String>()
        var recorded = 0
        for (id in manager.cameraIdList) {
            val profiles = VideoProfiles.probe(manager.getCameraCharacteristics(id))
            Log.i(TAG, "camera $id profiles: $profiles")
            if (profiles.isEmpty()) continue
            val engine = Camera2Engine(context, registry())
            try {
                startPreview(engine, id)
                for (p in profiles) {
                    for (codec in listOf("avc", "hevc")) {
                        if (p[codec] != true) continue
                        val size = Size(p["width"] as Int, p["height"] as Int)
                        val name = "camera $id ${size.width}x${size.height}@${p["fps"]} $codec"
                        runCatching {
                            problems += recordAndCheck(engine, size, p["fps"] as Int, codec)
                                .map { "$name: $it" }
                            recorded++
                        }.onFailure { problems += "$name: $it" }
                    }
                }
            } finally {
                engine.dispose()
            }
        }
        assertTrue("No camera offered a recordable profile", recorded > 0)
        assertTrue(problems.joinToString("\n"), problems.isEmpty())
    }

    @Test
    fun recordingCanRestartImmediately() {
        val engine = Camera2Engine(context, registry())
        try {
            val id = firstCamera()
            val sizes = profiles(id).map { Size(it["width"] as Int, it["height"] as Int) }.distinct()
            startPreview(engine, id)
            repeat(8) { i ->
                start(engine, sizes[i % sizes.size], 30, "avc")
                Thread.sleep(400)
                assertTrue(inspect(stop(engine)["path"] as String).frames > 0)
            }
        } finally {
            engine.dispose()
        }
    }

    @Test
    fun largestSizeHoldsItsFrameRate() {
        val id = firstCamera()
        val best = profiles(id).filter { it["fps"] == 30 }.maxByOrNull { it["width"] as Int }!!
        val engine = Camera2Engine(context, registry())
        try {
            startPreview(engine, id)
            for (codec in listOf("avc", "hevc").filter { best[it] == true }) {
                start(engine, Size(best["width"] as Int, best["height"] as Int), 30, codec, 28_000_000)
                Thread.sleep(20_000)
                val result = stop(engine)
                val video = inspect(result["path"] as String)
                Log.i(TAG, "sustained ${best["width"]} $codec -> $result $video")
                val dropped = result["droppedFrames"] as Int
                if (!isEmulator) assertTrue("$codec dropped $dropped", dropped <= video.frames * 0.02)
                assertTrue(abs(video.videoEndUs - video.audioEndUs) < 200_000)
            }
        } finally {
            engine.dispose()
        }
    }

    @Test
    fun pausedTimeIsRemovedFromTheFile() {
        val engine = Camera2Engine(context, registry())
        try {
            startPreview(engine, firstCamera())
            start(engine, Size(1920, 1080), 30, "avc")
            Thread.sleep(1500)
            engine.pauseRecording()
            Thread.sleep(2000)
            engine.resumeRecording()
            Thread.sleep(1500)
            val video = inspect(stop(engine)["path"] as String)
            assertTrue("duration ${video.videoEndUs}us", video.videoEndUs in 2_000_000..3_900_000)
            assertTrue("gap ${video.maxGapUs}us", video.maxGapUs < 1_000_000)
            assertTrue(abs(video.videoEndUs - video.audioEndUs) < 300_000)
        } finally {
            engine.dispose()
        }
    }

    @Test
    fun closingTheCameraKeepsTheRecording() {
        val engine = Camera2Engine(context, registry())
        try {
            startPreview(engine, firstCamera())
            start(engine, Size(1920, 1080), 30, "avc")
            Thread.sleep(1500)
            engine.stopPreview()
            assertTrue(inspect(stop(engine)["path"] as String).frames > 0)
        } finally {
            engine.dispose()
        }
    }

    /** Another client takes the camera, as a second camera app or a video call would. */
    @Test
    fun lostCameraComesBackByItself() {
        val engine = Camera2Engine(context, registry())
        val states = LinkedBlockingQueue<String>()
        engine.onCameraState = { states += it }
        try {
            val id = firstCamera()
            startPreview(engine, id)
            assertPreviewRuns("before")

            stealCamera(id) { assertEquals("lost", states.poll(5, TimeUnit.SECONDS)) }
            assertEquals("recovered", states.poll(10, TimeUnit.SECONDS))
            assertPreviewRuns("after idle loss")

            start(engine, Size(1280, 720), 30, "avc")
            Thread.sleep(1500)
            stealCamera(id) {
                assertEquals("lost", states.poll(5, TimeUnit.SECONDS))
                assertTrue(inspect(stop(engine)["path"] as String).frames > 0)
            }
            assertEquals("recovered", states.poll(10, TimeUnit.SECONDS))
            assertPreviewRuns("after loss while recording")

            start(engine, Size(1920, 1080), 30, "avc")
            Thread.sleep(1500)
            assertTrue(inspect(stop(engine)["path"] as String).frames > 20)
            assertPreviewRuns("after recording again")
        } finally {
            engine.dispose()
        }
    }

    @Test
    fun lostCameraWaitsUntilTheAppIsVisible() {
        val engine = Camera2Engine(context, registry())
        val states = LinkedBlockingQueue<String>()
        engine.onCameraState = { states += it }
        try {
            val id = firstCamera()
            startPreview(engine, id)
            engine.setForeground(false)
            stealCamera(id) { assertEquals("lost", states.poll(5, TimeUnit.SECONDS)) }
            assertNull(states.poll(3, TimeUnit.SECONDS))
            engine.setForeground(true)
            assertEquals("recovered", states.poll(10, TimeUnit.SECONDS))
            assertPreviewRuns("after returning")

            stealCamera(id) {
                assertEquals("lost", states.poll(5, TimeUnit.SECONDS))
                engine.stopPreview()
            }
            assertNull("closed preview must stay closed", states.poll(3, TimeUnit.SECONDS))
        } finally {
            engine.dispose()
        }
    }

    @Test
    fun recoveryKeepsManualSettings() {
        val engine = Camera2Engine(context, registry())
        val states = LinkedBlockingQueue<String>()
        engine.onCameraState = { states += it }
        fun request() = Camera2Engine::class.java.getDeclaredField("previewBuilder")
            .apply { isAccessible = true }.get(engine) as CaptureRequest.Builder
        try {
            val id = firstCamera()
            startPreview(engine, id)
            engine.setManualControls(iso = 400, exposureTimeNs = 20_000_000, focusDistance = null)
            Thread.sleep(1000)
            val before = request()
            assertEquals(400, before.get(CaptureRequest.SENSOR_SENSITIVITY))
            stealCamera(id) { assertEquals("lost", states.poll(5, TimeUnit.SECONDS)) }
            assertEquals("recovered", states.poll(10, TimeUnit.SECONDS))
            val after = request()
            assertTrue(before !== after)
            for (key in listOf(
                CaptureRequest.SENSOR_SENSITIVITY,
                CaptureRequest.SENSOR_EXPOSURE_TIME,
                CaptureRequest.CONTROL_AE_MODE,
            )) {
                assertEquals(key.name, before.get(key), after.get(key))
            }
            assertPreviewRuns("with manual settings")
        } finally {
            engine.dispose()
        }
    }

    private fun stealCamera(id: String, whileHeld: () -> Unit) {
        val thread = HandlerThread("Thief").apply { start() }
        val opened = LinkedBlockingQueue<CameraDevice>()
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        @Suppress("MissingPermission")
        manager.openCamera(
            id,
            object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) { opened += camera }
                override fun onDisconnected(camera: CameraDevice) = camera.close()
                override fun onError(camera: CameraDevice, error: Int) = camera.close()
            },
            Handler(thread.looper),
        )
        val thief = opened.poll(5, TimeUnit.SECONDS)
        try {
            assertTrue("could not take the camera", thief != null)
            whileHeld()
        } finally {
            thief?.close()
            thread.quitSafely()
        }
    }

    private fun assertPreviewRuns(what: String) {
        val consumer = consumers.last()
        val before = consumer.frames.get()
        Thread.sleep(1500)
        val shown = consumer.frames.get() - before
        Log.i(TAG, "preview $what: $shown frames in 1.5s")
        assertTrue("$what: only $shown preview frames", shown >= 10)
    }

    /** Landscape-only encoders must still produce an upright portrait picture. */
    @Test
    fun rotatedEncodingLooksTheSameAsPortrait() {
        for (rotated in listOf(false, true)) {
            val consumer = TextureConsumer().also { consumers += it }
            val gl = GlPreviewRenderer(consumer.texture, 720, 1280, 720, 1280)
            val input = gl.initializeAndGetInputSurface()
            val mime = MediaFormat.MIMETYPE_VIDEO_AVC
            val name = android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS)
                .findEncoderForFormat(MediaFormat.createVideoFormat(mime, 1280, 720))
            val plan = VideoPlan(
                Size(1280, 720), 30, Range(30, 30), mime,
                EncoderChoice(name, rotated, Range(1, 20_000_000)),
            )
            val recorder = VideoRecorder(context, plan, 4_000_000, portrait = true)
            val surface = recorder.start()
            assertTrue(
                gl.attachRecordingSurface(
                    surface, recorder.encodeWidth, recorder.encodeHeight, recorder.rotated,
                    recorder::videoPtsNs,
                ),
            )
            repeat(20) {
                val canvas = input.lockCanvas(null)
                canvas.drawColor(Color.BLUE)
                val paint = Paint()
                paint.color = Color.RED
                canvas.drawRect(0f, 0f, 720f, 640f, paint)
                paint.color = Color.GREEN
                canvas.drawRect(0f, 0f, 360f, 640f, paint)
                input.unlockCanvasAndPost(canvas)
                Thread.sleep(33)
            }
            gl.detachRecordingSurface()
            val path = recorder.stop().path.also { files += it }
            gl.release()

            val retriever = MediaMetadataRetriever().apply { setDataSource(path) }
            val frame = checkNotNull(retriever.getFrameAtTime(200_000))
            retriever.release()
            assertEquals("rotated=$rotated", 720, frame.width)
            assertEquals("rotated=$rotated", 1280, frame.height)
            assertColor("top left, rotated=$rotated", Color.GREEN, frame.getPixel(180, 300))
            assertColor("top right, rotated=$rotated", Color.RED, frame.getPixel(540, 300))
            assertColor("bottom, rotated=$rotated", Color.BLUE, frame.getPixel(360, 1000))
        }
    }

    private fun recordAndCheck(engine: Camera2Engine, size: Size, fps: Int, codec: String): List<String> {
        start(engine, size, fps, codec)
        Thread.sleep(3000)
        val result = stop(engine)
        val video = inspect(result["path"] as String)
        Log.i(TAG, "${size.width}x${size.height}@$fps $codec -> $result $video")
        return buildList {
            if (maxOf(video.width, video.height) != size.width ||
                minOf(video.width, video.height) != size.height
            ) add("file is ${video.width}x${video.height}")
            val mime = if (codec == "hevc") "video/hevc" else "video/avc"
            if (video.mime != mime) add("codec is ${video.mime}")
            if (!video.startsWithKeyframe) add("does not start with a keyframe")
            if (video.audioStartUs !in 0..60_000) add("audio starts at ${video.audioStartUs}us")
            if (abs(video.videoEndUs - video.audioEndUs) > 200_000) {
                add("video ends ${video.videoEndUs}us, audio ${video.audioEndUs}us")
            }
            // Emulated cameras and encoders cannot promise real-time rates.
            if (!isEmulator && abs(video.fps - fps) > fps * 0.05) add("measured ${video.fps}fps")
        }
    }

    private data class Inspection(
        val mime: String,
        val width: Int,
        val height: Int,
        val frames: Int,
        val fps: Double,
        val startsWithKeyframe: Boolean,
        val videoEndUs: Long,
        val audioStartUs: Long,
        val audioEndUs: Long,
        val maxGapUs: Long,
    )

    private fun inspect(path: String): Inspection {
        files += path
        val extractor = MediaExtractor().apply { setDataSource(path) }
        try {
            val formats = (0 until extractor.trackCount).map { extractor.getTrackFormat(it) }
            val v = formats.indexOfFirst { it.getString(MediaFormat.KEY_MIME)!!.startsWith("video/") }
            val a = formats.indexOfFirst { it.getString(MediaFormat.KEY_MIME)!!.startsWith("audio/") }
            assertTrue("missing a track", v >= 0 && a >= 0)
            extractor.selectTrack(v)
            val keyframe = extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
            val video = times(extractor)
            extractor.unselectTrack(v)
            extractor.selectTrack(a)
            extractor.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            val audio = times(extractor)
            return Inspection(
                mime = formats[v].getString(MediaFormat.KEY_MIME)!!,
                width = formats[v].getInteger(MediaFormat.KEY_WIDTH),
                height = formats[v].getInteger(MediaFormat.KEY_HEIGHT),
                frames = video.size,
                fps = (video.size - 1) * 1e6 / (video.last() - video.first()),
                startsWithKeyframe = keyframe,
                videoEndUs = video.last(),
                audioStartUs = audio.first() - video.first(),
                audioEndUs = audio.last(),
                maxGapUs = video.zipWithNext { x, y -> y - x }.maxOrNull() ?: 0,
            )
        } finally {
            extractor.release()
        }
    }

    private fun times(extractor: MediaExtractor): List<Long> = buildList {
        while (extractor.sampleTime >= 0) {
            add(extractor.sampleTime)
            extractor.advance()
        }
    }

    private fun profiles(id: String) = VideoProfiles.probe(
        (context.getSystemService(Context.CAMERA_SERVICE) as CameraManager)
            .getCameraCharacteristics(id),
    )

    private fun firstCamera() =
        (context.getSystemService(Context.CAMERA_SERVICE) as CameraManager).let { manager ->
            manager.cameraIdList.first {
                manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) != null
            }
        }

    private fun startPreview(engine: Camera2Engine, id: String) = await("preview") { done ->
        engine.startPreview(id, 1920, 1080, { done(null) }, { code, msg -> done("$code $msg") })
    }

    private fun start(
        engine: Camera2Engine,
        size: Size,
        fps: Int,
        codec: String,
        bitrate: Int = 16_000_000,
    ) =
        await("record") { done ->
            engine.startRecording(
                width = size.width,
                height = size.height,
                fps = fps,
                bitrate = bitrate,
                useHevc = codec == "hevc",
                onError = { code, msg -> done("$code $msg") },
                onStarted = { done(null) },
            )
        }

    private fun stop(engine: Camera2Engine) = engine.stopRecording().also { result ->
        (result["thumbnailPath"] as? String)?.let { files += it }
    }

    private fun await(what: String, block: ((String?) -> Unit) -> Unit) {
        val latch = CountDownLatch(1)
        var error: String? = null
        block {
            error = it
            latch.countDown()
        }
        assertTrue("$what timed out", latch.await(10, TimeUnit.SECONDS))
        assertNull(what, error)
    }

    private fun assertColor(what: String, expected: Int, actual: Int) {
        val close = listOf(
            Color.red(expected) - Color.red(actual),
            Color.green(expected) - Color.green(actual),
            Color.blue(expected) - Color.blue(actual),
        ).all { abs(it) < 60 }
        assertTrue("$what: ${Integer.toHexString(actual)}", close)
    }

    private fun registry(): TextureRegistry = object : TextureRegistry {
        override fun createSurfaceTexture() =
            TextureConsumer().also { consumers += it }.let { consumer ->
                object : TextureRegistry.SurfaceTextureEntry {
                    override fun surfaceTexture() = consumer.texture
                    override fun id() = 1L
                    override fun release() = consumer.release()
                }
            }

        override fun registerSurfaceTexture(surfaceTexture: SurfaceTexture) = error("unused")
        override fun createImageTexture() = error("unused")
        override fun createSurfaceProducer() = error("unused")
        override fun createSurfaceProducer(lifecycle: TextureRegistry.SurfaceLifecycle) =
            error("unused")
    }

    /** Stands in for Flutter by consuming preview frames, so the producer never stalls. */
    private class TextureConsumer {
        private val thread = HandlerThread("TestConsumer").apply { start() }
        lateinit var texture: SurfaceTexture
            private set
        private var released = false
        val frames = AtomicInteger()

        init {
            val handler = Handler(thread.looper)
            val latch = CountDownLatch(1)
            handler.post {
                val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
                EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)
                val configs = arrayOfNulls<EGLConfig>(1)
                EGL14.eglChooseConfig(
                    display,
                    intArrayOf(
                        EGL14.EGL_RENDERABLE_TYPE, 0x0040,
                        EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                        EGL14.EGL_NONE,
                    ),
                    0, configs, 0, 1, IntArray(1), 0,
                )
                val eglContext = EGL14.eglCreateContext(
                    display, configs[0], EGL14.EGL_NO_CONTEXT,
                    intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0,
                )
                val pbuffer = EGL14.eglCreatePbufferSurface(
                    display, configs[0],
                    intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0,
                )
                EGL14.eglMakeCurrent(display, pbuffer, pbuffer, eglContext)
                val ids = IntArray(1)
                GLES30.glGenTextures(1, ids, 0)
                texture = SurfaceTexture(ids[0]).apply {
                    setOnFrameAvailableListener({
                        frames.incrementAndGet()
                        if (!released) it.updateTexImage()
                    }, handler)
                }
                latch.countDown()
            }
            check(latch.await(5, TimeUnit.SECONDS))
        }

        fun release() {
            if (released) return
            released = true
            texture.release()
            thread.quitSafely()
        }
    }

    private companion object {
        const val TAG = "LumoraVideoTest"
        val isEmulator = android.os.Build.HARDWARE in setOf("ranchu", "goldfish")
    }
}
