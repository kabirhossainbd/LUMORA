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
    textureRegistry: TextureRegistry,
    private val permissionRequester: ((Map<String, Boolean>) -> Unit) -> Unit,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val telemetryChannel = EventChannel(messenger, TELEMETRY_CHANNEL_NAME)
    private val thermalMonitor = ThermalMonitor(context)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val engine = Camera2Engine(context, textureRegistry)

    init {
        channel.setMethodCallHandler(this)
        telemetryChannel.setStreamHandler(thermalMonitor)
        engine.onHistogramSample = { bins -> thermalMonitor.emitHistogram(bins) }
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
            "startRecording" -> {
                val fps = call.argument<Int>("fps") ?: 30
                val bitrate = call.argument<Int>("bitrate") ?: 16_000_000
                val replied = AtomicBoolean(false)
                engine.startRecording(
                    fps = fps,
                    bitrate = bitrate,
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
                result.success(engine.stopRecording())
            }
            "processPhoto" -> {
                val originalPath = call.argument<String>("originalPath")
                val recipe = call.argument<Map<String, Any?>>("recipe")
                val cubeText = call.argument<String>("cubeText")
                if (originalPath.isNullOrEmpty() || recipe == null) {
                    result.error("INVALID_ARGS", "originalPath and recipe are required.", null)
                    return
                }
                Thread {
                    runCatching {
                        processPhotoOffThread(originalPath, recipe, cubeText)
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
            else -> result.notImplemented()
        }
    }

    private fun processPhotoOffThread(
        originalPath: String,
        recipe: Map<String, Any?>,
        cubeText: String?,
    ): Map<String, Any> {
        val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
        val bmp = BitmapFactory.decodeFile(originalPath, opts)
            ?: error("Unable to decode $originalPath")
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

        val origFile = File(originalPath)
        val baseName = origFile.nameWithoutExtension
        val processedFile = File(origFile.parentFile, "${baseName}_processed.jpg")
        FileOutputStream(processedFile).use { out ->
            outBmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
        }
        outBmp.recycle()

        val sidecarFile = File(origFile.parentFile, "${baseName}.lumora.json")
        val json = JSONObject(recipe).apply {
            put("originalPath", originalPath)
            put("processedPath", processedFile.absolutePath)
            put("engineVersion", LumoraNativeBridge.nativeEngineVersion())
        }
        sidecarFile.writeText(json.toString(2))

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

    fun dispose() {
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
