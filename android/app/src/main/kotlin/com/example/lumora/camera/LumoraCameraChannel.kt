package com.example.lumora.camera

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Versioned v1 platform channel bridge for LUMORA's native camera SDK.
 */
class LumoraCameraChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    private val textureRegistry: TextureRegistry,
    private val permissionRequester: ((Map<String, Boolean>) -> Unit) -> Unit,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val telemetryChannel = EventChannel(messenger, TELEMETRY_CHANNEL_NAME)
    private val thermalMonitor = ThermalMonitor(context)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val engine = Camera2Engine(context, textureRegistry)

    private var playerTextureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var playerSurface: android.view.Surface? = null
    private var mediaPlayer: android.media.MediaPlayer? = null

    init {
        channel.setMethodCallHandler(this)
        telemetryChannel.setStreamHandler(thermalMonitor)
        engine.onHistogramSample = { bins -> thermalMonitor.emitHistogram(bins) }
        engine.onFaceVisible = { visible -> thermalMonitor.emitFaceVisible(visible) }
        engine.onCameraState = { state -> thermalMonitor.emitCameraState(state) }
        engine.onAudioLevel = { level -> thermalMonitor.emitAudioLevel(level) }
        LumoraNativeBridge.nativeRegisterEngine(engine)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPlatformInfo" -> {
                result.success(
                    mapOf(
                        "contractVersion" to CONTRACT_VERSION,
                        "platform" to "android",
                        "engineVersion" to LumoraNativeBridge.nativeEngineVersion(),
                        "osVersion" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                    ),
                )
            }
            "getAppPrefs" -> {
                val prefs = context.getSharedPreferences("lumora_prefs", Context.MODE_PRIVATE)
                val stat = android.os.StatFs(context.filesDir.absolutePath)
                val totalBytes = stat.totalBytes
                val freeBytes = stat.availableBytes
                val usedBytes = (totalBytes - freeBytes).coerceAtLeast(0L)
                result.success(
                    mapOf(
                        "onboardingSeen" to prefs.getBoolean("onboarding_seen", false),
                        "storageTotalBytes" to totalBytes,
                        "storageUsedBytes" to usedBytes,
                    ),
                )
            }
            "setOnboardingSeen" -> {
                val seen = call.argument<Boolean>("seen") ?: true
                context.getSharedPreferences("lumora_prefs", Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean("onboarding_seen", seen)
                    .apply()
                result.success(null)
            }
            "requestPermissions" -> {
                permissionRequester { status ->
                    mainHandler.post { result.success(status) }
                }
            }
            "probeCapabilities" -> {
                val cameras = CapabilityProbe.probeAllCameras(context)
                result.success(
                    mapOf(
                        "contractVersion" to CONTRACT_VERSION,
                        "platform" to "android",
                        "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}",
                        "cameras" to cameras,
                    ),
                )
            }
            "startPreview" -> {
                val cameraId = call.argument<String>("cameraId") ?: "0"
                val width = call.argument<Int>("width") ?: 1920
                val height = call.argument<Int>("height") ?: 1080
                val replied = AtomicBoolean(false)
                engine.startPreview(
                    cameraId = cameraId,
                    width = width,
                    height = height,
                    onReady = { payload ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.success(payload) }
                        }
                    },
                    onError = { code, msg ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.error(code, msg, null) }
                        }
                    },
                )
            }
            "stopPreview" -> {
                engine.stopPreview()
                result.success(null)
            }
            "setManualControls" -> {
                val iso = call.argument<Int>("iso")
                val exposureNs = call.argument<Number>("exposureTimeNs")?.toLong()
                val focus = call.argument<Number>("focusDistanceDiopters")?.toFloat()
                val wbKelvin = call.argument<Number>("wbKelvin")?.toFloat()
                val resetAll = call.argument<Boolean>("resetAll") ?: false
                engine.setManualControls(iso, exposureNs, focus, wbKelvin, resetAll)
                result.success(null)
            }
            "setLut" -> {
                val cubeText = call.argument<String>("cubeText")
                val intensity = call.argument<Number>("intensity")?.toFloat() ?: 1.0f
                engine.setLut(cubeText, intensity)
                result.success(null)
            }
            "setLutIntensity" -> {
                engine.setLutIntensity(call.argument<Number>("intensity")?.toFloat() ?: 1.0f)
                result.success(null)
            }
            "setFocusPoint" -> {
                val x = call.argument<Number>("x")?.toFloat() ?: 0.5f
                val y = call.argument<Number>("y")?.toFloat() ?: 0.5f
                engine.setFocusPoint(x, y)
                result.success(null)
            }
            "setFlashMode" -> {
                val mode = call.argument<String>("mode") ?: "off"
                engine.setFlashMode(mode)
                result.success(null)
            }
            "setZoom" -> {
                val zoom = call.argument<Number>("zoom")?.toFloat() ?: 1.0f
                engine.setZoom(zoom)
                result.success(null)
            }
            "setAssists" -> {
                val focusPeaking = call.argument<Boolean>("focusPeaking") ?: false
                val zebras = call.argument<Boolean>("zebras") ?: false
                val falseColor = call.argument<Boolean>("falseColor") ?: false
                val histogram = call.argument<Boolean>("histogram") ?: false
                engine.setAssists(focusPeaking, zebras, falseColor, histogram)
                result.success(null)
            }
            "setExposureEv" -> {
                val ev = call.argument<Number>("ev")?.toFloat() ?: 0f
                engine.setExposureEv(ev)
                result.success(null)
            }
            "setStabilization" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                engine.setStabilization(enabled)
                result.success(null)
            }
            "setExposureLock" -> {
                val locked = call.argument<Boolean>("locked") ?: false
                engine.setExposureLock(locked)
                result.success(null)
            }
            "setPortraitBokeh" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                engine.setPortraitBokeh(enabled)
                result.success(null)
            }
            "setBeauty" -> {
                engine.setBeauty(BeautySettings.fromMap(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()))
                result.success(null)
            }
            "setFrame" -> {
                engine.setFrame(call.argument<ByteArray>("png"))
                result.success(null)
            }
            "setFrameAspect" -> {
                val aspect = call.argument<Number>("aspect")?.toFloat() ?: 0f
                engine.setFrameAspect(aspect)
                result.success(null)
            }
            "capturePhoto" -> {
                val captureRaw = call.argument<Boolean>("captureRaw") ?: false
                val replied = AtomicBoolean(false)
                engine.capturePhoto(
                    captureRaw = captureRaw,
                    onCaptured = { payload ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.success(payload) }
                        }
                    },
                    onError = { code, msg ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.error(code, msg, null) }
                        }
                    },
                )
            }
            "captureBurst" -> {
                val mode = call.argument<String>("mode") ?: "night"
                val count = call.argument<Int>("count") ?: 3
                val replied = AtomicBoolean(false)
                engine.captureBurst(
                    mode = mode,
                    count = count,
                    onCaptured = { payload ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.success(payload) }
                        }
                    },
                    onError = { code, msg ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.error(code, msg, null) }
                        }
                    },
                )
            }
            "startRecording" -> {
                val width = call.argument<Int>("width") ?: 1920
                val height = call.argument<Int>("height") ?: 1080
                val fps = call.argument<Int>("fps") ?: 30
                val bitrate = call.argument<Int>("bitrate") ?: 16_000_000
                val muted = call.argument<Boolean>("muted") ?: false
                val useHevc = call.argument<Boolean>("useHevc") ?: false
                val replied = AtomicBoolean(false)
                engine.startRecording(
                    width = width,
                    height = height,
                    fps = fps,
                    bitrate = bitrate,
                    muted = muted,
                    useHevc = useHevc,
                    onError = { code, msg ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.error(code, msg, null) }
                        }
                    },
                    onStarted = {
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post { result.success(null) }
                        }
                    },
                )
            }
            "stopRecording" -> {
                // Finalizing the file blocks, so keep it off the UI thread.
                Thread {
                    val outcome = runCatching { engine.stopRecording() }
                    mainHandler.post {
                        outcome.fold(
                            onSuccess = { result.success(it) },
                            onFailure = { result.error("RECORD_FAILED", it.message, null) },
                        )
                    }
                }.start()
            }
            "setRecordingMuted" -> {
                val muted = call.argument<Boolean>("muted") ?: false
                engine.setRecordingMuted(muted)
                result.success(null)
            }
            "pauseRecording" -> {
                engine.pauseRecording()
                result.success(null)
            }
            "resumeRecording" -> {
                engine.resumeRecording()
                result.success(null)
            }
            "openVideoTexture" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty() || !File(path).exists()) {
                    result.error("INVALID_ARGS", "Valid video path is required.", null)
                    return
                }
                closeVideoTextureInternal()
                val entry = textureRegistry.createSurfaceTexture()
                val surface = android.view.Surface(entry.surfaceTexture())
                val mp = android.media.MediaPlayer()
                val replied = AtomicBoolean(false)
                try {
                    mp.setDataSource(path)
                    mp.setSurface(surface)
                    mp.isLooping = true
                    mp.setOnPreparedListener { player ->
                        val w = player.videoWidth.coerceAtLeast(1)
                        val h = player.videoHeight.coerceAtLeast(1)
                        entry.surfaceTexture().setDefaultBufferSize(w, h)
                        player.start()
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post {
                                result.success(
                                    mapOf(
                                        "textureId" to entry.id(),
                                        "width" to w,
                                        "height" to h,
                                        "durationMs" to player.duration,
                                    ),
                                )
                            }
                        }
                    }
                    mp.setOnErrorListener { _, what, extra ->
                        if (replied.compareAndSet(false, true)) {
                            mainHandler.post {
                                result.error("PLAYER_ERROR", "MediaPlayer error $what/$extra", null)
                            }
                        }
                        true
                    }
                    playerTextureEntry = entry
                    playerSurface = surface
                    mediaPlayer = mp
                    mp.prepareAsync()
                } catch (err: Throwable) {
                    closeVideoTextureInternal()
                    if (replied.compareAndSet(false, true)) {
                        result.error("PLAYER_ERROR", err.message ?: "Failed to open video", null)
                    }
                }
            }
            "setVideoTexturePlayback" -> {
                val mp = mediaPlayer
                if (mp != null) {
                    val playing = call.argument<Boolean>("playing")
                    val muted = call.argument<Boolean>("muted")
                    val looping = call.argument<Boolean>("looping")
                    val speed = call.argument<Number>("speed")?.toFloat()
                    runCatching {
                        if (playing != null) {
                            if (playing && !mp.isPlaying) mp.start()
                            else if (!playing && mp.isPlaying) mp.pause()
                        }
                        if (muted != null) {
                            val v = if (muted) 0f else 1f
                            mp.setVolume(v, v)
                        }
                        if (looping != null) {
                            mp.isLooping = looping
                        }
                        if (speed != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            mp.playbackParams = mp.playbackParams.setSpeed(speed.coerceIn(0.25f, 2.0f))
                        }
                    }
                }
                result.success(null)
            }
            "seekVideoTexture" -> {
                val posMs = call.argument<Int>("positionMs") ?: 0
                runCatching { mediaPlayer?.seekTo(posMs.coerceAtLeast(0)) }
                result.success(null)
            }
            "getVideoTexturePosition" -> {
                val mp = mediaPlayer
                val pos = runCatching { mp?.currentPosition ?: 0 }.getOrDefault(0)
                val playing = runCatching { mp?.isPlaying ?: false }.getOrDefault(false)
                result.success(mapOf("positionMs" to pos, "isPlaying" to playing))
            }
            "closeVideoTexture" -> {
                closeVideoTextureInternal()
                result.success(null)
            }
            "playVideo" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty() || !File(path).exists()) {
                    result.error("INVALID_ARGS", "Valid video path is required.", null)
                    return
                }
                val intent = android.content.Intent(context, LumoraVideoPlayerActivity::class.java).apply {
                    putExtra(LumoraVideoPlayerActivity.EXTRA_VIDEO_PATH, path)
                    addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                result.success(null)
            }
            "processPhoto" -> {
                val originalPath = call.argument<String>("originalPath")
                val recipe = call.argument<Map<String, Any?>>("recipe")
                val cubeText = call.argument<String>("cubeText")
                val frame = call.argument<ByteArray>("frame")
                if (originalPath.isNullOrEmpty() || recipe == null) {
                    result.error("INVALID_ARGS", "originalPath and recipe are required.", null)
                    return
                }
                Thread {
                    runCatching {
                        processPhotoOffThread(originalPath, recipe, cubeText, frame)
                    }.onSuccess { payload ->
                        mainHandler.post { result.success(payload) }
                    }.onFailure { err ->
                        mainHandler.post {
                            result.error("PROCESS_ERROR", err.message ?: "Failed to process photo", null)
                        }
                    }
                }.start()
            }
            "saveToGallery" -> {
                val path = call.argument<String>("path")
                val isVideo = call.argument<Boolean>("isVideo") ?: false
                if (path.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "path is required.", null)
                    return
                }
                Thread {
                    runCatching {
                        saveFileToMediaStore(path, isVideo)
                    }.onSuccess { savedUri ->
                        mainHandler.post { result.success(savedUri) }
                    }.onFailure { err ->
                        mainHandler.post {
                            result.error("GALLERY_ERROR", err.message ?: "Failed to save to gallery", null)
                        }
                    }
                }.start()
            }
            "listSessionMedia" -> {
                Thread {
                    val files = context.filesDir.listFiles()
                        ?.filter { f ->
                            val name = f.name
                            name.startsWith("lumora_") &&
                                !name.endsWith("_preview_tmp.jpg") &&
                                !name.endsWith("_processed.jpg") &&
                                !name.endsWith("_thumb.jpg") &&
                                // Covers from older versions, which did not name their video.
                                !name.startsWith("lumora_thumb_") &&
                                (name.endsWith(".jpg") || name.endsWith(".dng") || name.endsWith(".mp4"))
                        }
                        ?.sortedByDescending { it.lastModified() }
                        ?.take(100)
                        ?: emptyList()
                    val items = files.map { f ->
                        val isVid = f.name.endsWith(".mp4")
                        val thumb = if (isVid) {
                            File(f.parentFile, "${f.nameWithoutExtension}_thumb.jpg")
                                .takeIf { it.exists() }?.absolutePath
                                ?: engine.extractVideoThumbnail(f.absolutePath)
                        } else {
                            null
                        }
                        val processed = if (!isVid) {
                            File(f.parentFile, "${f.nameWithoutExtension}_processed.jpg")
                                .takeIf { it.exists() }?.absolutePath
                        } else {
                            null
                        }
                        buildMap<String, Any> {
                            put("path", processed ?: f.absolutePath)
                            put("originalPath", f.absolutePath)
                            put("isVideo", isVid)
                            put("title", if (isVid) "VIDEO" else if (f.name.endsWith(".dng")) "RAW DNG" else "PHOTO")
                            if (thumb != null) put("thumbnailPath", thumb)
                        }
                    }
                    mainHandler.post { result.success(items) }
                }.start()
            }
            "deleteMediaFile" -> {
                val path = call.argument<String>("path")
                if (!path.isNullOrEmpty()) {
                    runCatching {
                        val f = File(path)
                        val base = f.nameWithoutExtension
                        f.delete()
                        File(f.parentFile, "${base}_thumb.jpg").delete()
                        File(f.parentFile, "${base}_preview_tmp.jpg").delete()
                        File(f.parentFile, "${base}_processed.jpg").delete()
                        File(f.parentFile, "${base}.lumora.json").delete()
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun processPhotoOffThread(
        originalPath: String,
        recipe: Map<String, Any?>,
        cubeText: String?,
        framePng: ByteArray?,
    ): Map<String, Any> {
        val maxEdge = (recipe["maxEdge"] as? Number)?.toInt() ?: 0
        val rotationTurns = ((recipe["rotationQuarterTurns"] as? Number)?.toInt() ?: 0) % 4

        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(originalPath, boundsOpts)
        var sampleSize = 1
        if (maxEdge > 0 && boundsOpts.outWidth > 0 && boundsOpts.outHeight > 0) {
            val longEdge = maxOf(boundsOpts.outWidth, boundsOpts.outHeight)
            while (longEdge / (sampleSize * 2) >= maxEdge) {
                sampleSize *= 2
            }
        }
        val opts = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inSampleSize = sampleSize
        }
        var bmp = BitmapFactory.decodeFile(originalPath, opts)
            ?: error("Unable to decode $originalPath")
        if (maxEdge > 0 && maxOf(bmp.width, bmp.height) > maxEdge) {
            val scale = maxEdge.toFloat() / maxOf(bmp.width, bmp.height).toFloat()
            val scaled = android.graphics.Bitmap.createScaledBitmap(
                bmp,
                (bmp.width * scale).toInt().coerceAtLeast(1),
                (bmp.height * scale).toInt().coerceAtLeast(1),
                true,
            )
            if (scaled !== bmp) bmp.recycle()
            bmp = scaled
        }
        // The decoder ignores the rotation that cameras store beside the pixels.
        val exif = runCatching { android.media.ExifInterface(originalPath) }.getOrNull()
        val degrees = 90 * rotationTurns + (exif?.let(PhotoEffects::rotationDegrees) ?: 0)
        if (degrees % 360 != 0) {
            val mat = android.graphics.Matrix().apply { postRotate(degrees.toFloat()) }
            val rotated = android.graphics.Bitmap.createBitmap(
                bmp, 0, 0, bmp.width, bmp.height, mat, true,
            )
            if (rotated !== bmp) bmp.recycle()
            bmp = rotated
        }
        val w = bmp.width
        val h = bmp.height
        val srcBuf = ByteBuffer.allocate(w * h * 4)
        bmp.copyPixelsToBuffer(srcBuf)
        val srcBytes = srcBuf.array()
        val dstBytes = ByteArray(srcBytes.size)

        fun f(key: String, def: Float): Float = (recipe[key] as? Number)?.toFloat() ?: def
        val params = floatArrayOf(
            f("exposureEv", 0f),
            f("contrast", 0f),
            f("highlights", 0f),
            f("shadows", 0f),
            f("wbKelvin", 5500f),
            f("wbTint", 0f),
            f("skinProtect", 0.5f),
            f("denoiseStrength", 0f),
            f("sharpenAmount", 0f),
            f("lutIntensity", 0f),
        )

        val ok = LumoraNativeBridge.nativeProcessRgba8(srcBytes, dstBytes, w, h, params, cubeText)
        bmp.recycle()
        if (!ok) error("C++ engine processing failed")

        val histogram = LumoraNativeBridge.nativeComputeLumaHistogram(dstBytes, w, h, 32)
            ?.map { it.toDouble() } ?: emptyList()

        val outBmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        outBmp.copyPixelsFromBuffer(ByteBuffer.wrap(dstBytes))
        if (framePng != null) {
            val frame = BitmapFactory.decodeByteArray(framePng, 0, framePng.size)
            if (frame != null) {
                android.graphics.Canvas(outBmp).drawBitmap(
                    frame, null, android.graphics.Rect(0, 0, w, h),
                    android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG),
                )
                frame.recycle()
            }
        }

        val origFile = File(originalPath)
        val baseName = origFile.nameWithoutExtension
        val suffix = if (maxEdge > 0) "_preview_tmp.jpg" else "_processed.jpg"
        val processedFile = File(origFile.parentFile, "${baseName}$suffix")
        FileOutputStream(processedFile).use { out ->
            outBmp.compress(Bitmap.CompressFormat.JPEG, if (maxEdge > 0) 88 else 95, out)
        }
        outBmp.recycle()
        if (maxEdge <= 0 && exif != null) {
            PhotoEffects.copyMetadata(exif, processedFile.absolutePath, w, h)
        }

        val sidecarFile = File(origFile.parentFile, "${baseName}.lumora.json")
        if (maxEdge <= 0) {
            val json = JSONObject(recipe).apply {
                put("originalPath", originalPath)
                put("processedPath", processedFile.absolutePath)
                put("engineVersion", LumoraNativeBridge.nativeEngineVersion())
            }
            sidecarFile.writeText(json.toString(2))
        }

        return mapOf(
            "originalPath" to originalPath,
            "processedPath" to processedFile.absolutePath,
            "sidecarPath" to sidecarFile.absolutePath,
            "width" to w,
            "height" to h,
            "histogram" to histogram,
        )
    }

    private fun saveFileToMediaStore(path: String, isVideo: Boolean): String {
        val file = File(path)
        if (!file.exists()) error("File does not exist: $path")

        val resolver = context.contentResolver
        val collection = if (isVideo) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, if (isVideo) "video/mp4" else "image/jpeg")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val dir = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$dir/LUMORA")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
        }

        val uri = resolver.insert(collection, values)
            ?: error("MediaStore insert returned null")

        resolver.openOutputStream(uri)?.use { out ->
            file.inputStream().use { input -> input.copyTo(out) }
        } ?: error("Failed to open MediaStore output stream")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        }
        return uri.toString()
    }

    private fun closeVideoTextureInternal() {
        runCatching { mediaPlayer?.stop() }
        runCatching { mediaPlayer?.release() }
        mediaPlayer = null
        runCatching { playerSurface?.release() }
        playerSurface = null
        runCatching { playerTextureEntry?.release() }
        playerTextureEntry = null
    }

    fun setForeground(visible: Boolean) = engine.setForeground(visible)

    fun dispose() {
        closeVideoTextureInternal()
        LumoraNativeBridge.nativeUnregisterEngine()
        channel.setMethodCallHandler(null)
        telemetryChannel.setStreamHandler(null)
        engine.dispose()
    }

    companion object {
        const val CHANNEL_NAME = "com.lumora.camera/v1"
        const val TELEMETRY_CHANNEL_NAME = "com.lumora.camera/v1/telemetry"
        const val CONTRACT_VERSION = "1.0.0"
    }
}
