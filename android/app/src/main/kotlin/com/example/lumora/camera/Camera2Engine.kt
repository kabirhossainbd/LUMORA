package com.example.lumora.camera

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.DngCreator
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.MeteringRectangle
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.RggbChannelVector
import android.hardware.camera2.params.SessionConfiguration
import android.media.ExifInterface
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import androidx.annotation.Keep
import androidx.core.content.ContextCompat
import io.flutter.view.TextureRegistry
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Native Camera2 engine managing device lifecycle, gated manual controls,
 * zero-copy GL preview output, and original-preserving still capture.
 */
class Camera2Engine(
    private val context: Context,
    private val textureRegistry: TextureRegistry,
) {
    private val cameraThread = HandlerThread("LumoraCamera2").apply { start() }
    private val cameraHandler = Handler(cameraThread.looper)

    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var renderer: GlPreviewRenderer? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null
    private var rawImageReader: ImageReader? = null
    private var previewBuilder: CaptureRequest.Builder? = null
    private var activeCharacteristics: CameraCharacteristics? = null
    private var activeWidth = 1920
    private var activeHeight = 1080
    private var previewInputSize = android.util.Size(1920, 1080)
    private var previewSurface: android.view.Surface? = null

    private val recordLock = Any()
    private var videoRecorder: VideoRecorder? = null
    private var recordingStarting = false

    /** File finalized by a camera interruption, handed over on the next stop request. */
    private var interruptedRecording: Map<String, Any>? = null

    /** Frame rate locked while recording, or null during normal preview. */
    @Volatile
    private var recordingFps: Int? = null
    private var recordingUsesOwnSession = false
    private var previewFrameRate: PreviewFrameRate? = null

    @Volatile
    private var lastAutoExposureTimeNs: Long = 16_666_666L

    @Volatile
    private var lastAutoIso: Int = 200

    @Volatile
    private var activeFlashMode: String = "off"

    @Volatile
    private var sessionGeneration: Long = 0L

    /** What is needed to reopen the camera behind the same preview texture. */
    private var activeCameraId: String? = null
    private val recovery = CameraRecovery(
        context.getSystemService(Context.CAMERA_SERVICE) as CameraManager,
        cameraHandler,
        ::reopenCamera,
    )

    /** Raised whenever the camera is lost, so a recording that was starting is abandoned. */
    private var cameraLossCount = 0

    /** Receives "lost" when the system takes the camera away and "recovered" once it is back. */
    var onCameraState: ((String) -> Unit)? = null

    var onHistogramSample: ((FloatArray) -> Unit)? = null
    var onFaceVisible: ((Boolean) -> Unit)? = null
    var onAudioLevel: ((Float) -> Unit)? = null

    /** Effects the user switched on. Kept here because every camera start makes a new renderer. */
    private data class Effects(
        val lutCube: String? = null,
        val lutIntensity: Float = 0f,
        val focusPeaking: Boolean = false,
        val zebras: Boolean = false,
        val falseColor: Boolean = false,
        val histogram: Boolean = false,
        val portraitBlur: Boolean = false,
        val beauty: BeautySettings = BeautySettings(),
        val frame: android.graphics.Bitmap? = null,
        val focusX: Float = 0.5f,
        val focusY: Float = 0.5f,
        val frameAspect: Float = 0f,
    )

    @Volatile
    private var effects = Effects()

    /** Zoom done by the preview shader on top of the camera's own. */
    @Volatile
    private var previewZoom: Float = 1f

    private var pendingIso: Int? = null
    private var pendingExposureNs: Long? = null
    private var pendingFocus: Float? = null
    private var pendingWbKelvin: Float? = null
    private var pendingIsAutoAe: Boolean = false
    private var pendingResetAll: Boolean = false

    private val previewCaptureCallback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult,
        ) {
            if (request.get(CaptureRequest.CONTROL_AE_MODE) !=
                CameraMetadata.CONTROL_AE_MODE_OFF
            ) {
                result.get(CaptureResult.SENSOR_EXPOSURE_TIME)?.let {
                    lastAutoExposureTimeNs = it
                }
                result.get(CaptureResult.SENSOR_SENSITIVITY)?.let {
                    lastAutoIso = it
                }
                adaptPreviewFrameRate()
            }
        }
    }

    /** Runs on [cameraHandler] for every automatically exposed picture. */
    private fun adaptPreviewFrameRate() {
        if (recordingFps != null) return
        val rate = previewFrameRate ?: return
        if (!rate.onPicture(lastAutoIso, lastAutoExposureTimeNs)) return
        val builder = previewBuilder ?: return
        builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, rate.current)
        runCatching {
            captureSession?.setRepeatingRequest(
                builder.build(), previewCaptureCallback, cameraHandler,
            )
        }
    }

    private val applyManualRunnable = Runnable {
        applyPendingManualControls()
    }

    fun startPreview(
        cameraId: String,
        width: Int,
        height: Int,
        onReady: (Map<String, Any>) -> Unit,
        onError: (String, String) -> Unit,
    ) {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA)
            != PackageManager.PERMISSION_GRANTED
        ) {
            onError("PERMISSION_DENIED", "Camera permission is not granted.")
            return
        }

        stopPreview()
        val generation = ++sessionGeneration
        activeCameraId = cameraId

        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val chars = try {
            manager.getCameraCharacteristics(cameraId)
        } catch (err: Throwable) {
            onError("CAMERA_ERROR", err.message ?: "Failed to read camera characteristics.")
            return
        }
        activeCharacteristics = chars
        previewFrameRate = PreviewFrameRate(
            chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
                ?.toList().orEmpty(),
        )

        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val supportedSizes = map?.getOutputSizes(android.graphics.SurfaceTexture::class.java)
        val chosenSize = supportedSizes
            ?.filter { it.width <= 1920 && it.height <= 1080 }
            ?.maxByOrNull { it.width * it.height }
            ?: android.util.Size(width, height)

        val sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        val isPortraitRotated = sensorOrientation == 90 || sensorOrientation == 270
        val outW = if (isPortraitRotated) chosenSize.height else chosenSize.width
        val outH = if (isPortraitRotated) chosenSize.width else chosenSize.height

        activeWidth = outW
        activeHeight = outH

        val entry = textureRegistry.createSurfaceTexture()
        textureEntry = entry
        val glRenderer = GlPreviewRenderer(
            outputSurfaceTexture = entry.surfaceTexture(),
            inputWidth = chosenSize.width,
            inputHeight = chosenSize.height,
            outputWidth = outW,
            outputHeight = outH,
            screenWidth = context.resources.displayMetrics.run { minOf(widthPixels, heightPixels) },
        ).apply {
            onHistogramSample = this@Camera2Engine.onHistogramSample
            onFaceVisible = this@Camera2Engine.onFaceVisible
        }
        renderer = glRenderer
        val previewSurface = glRenderer.initializeAndGetInputSurface()
        this.previewSurface = previewSurface
        previewInputSize = chosenSize
        previewZoom = 1f
        with(effects) {
            glRenderer.updateLut(lutCube, lutIntensity)
            glRenderer.setAssists(focusPeaking, zebras, falseColor, histogram)
            glRenderer.setPortraitBokeh(portraitBlur)
            glRenderer.setBeauty(beauty)
            glRenderer.setFrame(frame)
            glRenderer.setFocusCenter(focusX, focusY)
            glRenderer.setFrameAspect(frameAspect)
        }

        val jpegSizes = map?.getOutputSizes(ImageFormat.JPEG)
        val previewRatio = chosenSize.width.toDouble() / chosenSize.height.toDouble()
        val stillSize = jpegSizes
            ?.filter { kotlin.math.abs((it.width.toDouble() / it.height.toDouble()) - previewRatio) < 0.08 }
            ?.maxByOrNull { it.width * it.height }
            ?: jpegSizes?.maxByOrNull { it.width * it.height }
            ?: chosenSize
        val reader = ImageReader.newInstance(stillSize.width, stillSize.height, ImageFormat.JPEG, 2)
        imageReader = reader

        val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val supportsRaw = caps.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_RAW)
        val rawSize = if (supportsRaw) {
            map?.getOutputSizes(ImageFormat.RAW_SENSOR)?.maxByOrNull { it.width * it.height }
        } else {
            null
        }
        val rawReader = rawSize?.let {
            ImageReader.newInstance(it.width, it.height, ImageFormat.RAW_SENSOR, 2)
        }
        rawImageReader = rawReader

        openCameraDevice(
            cameraId,
            generation,
            onReady = {
                onReady(mapOf("textureId" to entry.id(), "width" to outW, "height" to outH))
            },
            onError = onError,
        )
    }

    /**
     * Opens the camera onto the existing preview surfaces. Reports exactly one of [onReady]
     * or [onError]; a failure after [onReady] starts recovery instead.
     */
    @SuppressLint("MissingPermission")
    private fun openCameraDevice(
        cameraId: String,
        generation: Long,
        onReady: () -> Unit,
        onError: (String, String) -> Unit,
    ) {
        var settled = false
        var ready = false
        val fail = { code: String, message: String ->
            if (!settled) {
                settled = true
                onError(code, message)
            }
        }
        val callback = object : CameraDevice.StateCallback() {
            override fun onOpened(camera: CameraDevice) {
                val surface = previewSurface
                if (generation != sessionGeneration || settled || surface == null) {
                    runCatching { camera.close() }
                    fail("CAMERA_CLOSED", "Camera was closed.")
                    return
                }
                cameraDevice = camera
                val builder = try {
                    createPreviewBuilder(camera, surface)
                } catch (err: Throwable) {
                    closeDevice(camera)
                    fail("SESSION_FAILED", err.message ?: "Failed to create Camera2 session.")
                    return
                }
                previewBuilder = builder
                replaceSession(camera, builder, previewTargets(), generation) { error ->
                    if (error != null) {
                        closeDevice(camera)
                        fail("SESSION_FAILED", error)
                    } else if (!settled) {
                        settled = true
                        ready = true
                        onReady()
                    }
                }
            }

            override fun onDisconnected(camera: CameraDevice) =
                lost(camera, "CAMERA_DISCONNECTED", "The camera was taken by another app.")

            override fun onError(camera: CameraDevice, error: Int) =
                lost(camera, "CAMERA_ERROR", "CameraDevice error code $error")

            private fun lost(camera: CameraDevice, code: String, message: String) {
                if (ready) {
                    handleCameraLost(camera, generation, message)
                } else {
                    closeDevice(camera)
                    fail(code, message)
                }
            }
        }
        try {
            val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            manager.openCamera(cameraId, callback, cameraHandler)
        } catch (err: Throwable) {
            cameraHandler.post {
                fail("CAMERA_OPEN_FAILED", err.message ?: "Failed to open Camera2 device.")
            }
        }
    }

    /** Builds a preview request, carrying over the settings of a previous camera connection. */
    private fun createPreviewBuilder(
        camera: CameraDevice,
        surface: android.view.Surface,
    ): CaptureRequest.Builder {
        val builder = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
        builder.addTarget(surface)
        previewFrameRate?.current?.let {
            builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it)
        }
        previewBuilder?.build()?.let { previous ->
            for (key in previous.keys) {
                @Suppress("UNCHECKED_CAST")
                val typed = key as CaptureRequest.Key<Any>
                runCatching { builder.set(typed, previous.get(typed)) }
            }
        }
        return builder
    }

    private fun previewTargets() =
        listOfNotNull(previewSurface, imageReader?.surface, rawImageReader?.surface)

    private fun closeDevice(camera: CameraDevice) {
        runCatching { camera.close() }
        if (cameraDevice === camera) cameraDevice = null
    }

    /** Must run on [cameraHandler]. Saves any recording, then brings the preview back. */
    private fun handleCameraLost(camera: CameraDevice, generation: Long, reason: String) {
        if (generation != sessionGeneration || cameraDevice !== camera) {
            runCatching { camera.close() }
            return
        }
        Log.w(TAG, "Camera lost: $reason")
        synchronized(recordLock) { cameraLossCount++ }
        finishInterruptedRecording()
        closeDevice(camera)
        if (generation != sessionGeneration) return
        resetRecordingRequest()
        renderer?.setInputSize(previewInputSize.width, previewInputSize.height)
        onCameraState?.invoke("lost")
        activeCameraId?.let(recovery::start)
    }

    private fun reopenCamera() {
        val generation = sessionGeneration
        val cameraId = activeCameraId ?: return
        openCameraDevice(
            cameraId,
            generation,
            onReady = {
                recovery.stop()
                Log.i(TAG, "Camera recovered")
                onCameraState?.invoke("recovered")
            },
            onError = { code, message ->
                Log.w(TAG, "Camera reopen failed: $code $message")
                if (generation == sessionGeneration) recovery.attemptFailed()
            },
        )
    }

    /** Tells the engine whether the app is on screen; the camera cannot be opened otherwise. */
    fun setForeground(visible: Boolean) = recovery.setForeground(visible)

    @Keep
    fun setManualControlsFfi(
        iso: Int,
        exposureTimeNs: Long,
        focusDistance: Float,
        wbKelvin: Float,
        resetAll: Boolean,
    ) {
        setManualControls(
            iso = if (iso >= 0) iso else null,
            exposureTimeNs = if (exposureTimeNs >= 0L) exposureTimeNs else null,
            focusDistance = if (focusDistance >= 0f) focusDistance else null,
            wbKelvin = if (wbKelvin >= 0f) wbKelvin else null,
            resetAll = resetAll,
        )
    }

    @Keep
    fun setZoomFfi(zoom: Float) {
        setZoom(zoom)
    }

    @Keep
    fun setFocusPointFfi(normX: Float, normY: Float) {
        setFocusPoint(normX, normY)
    }

    fun setManualControls(
        iso: Int?,
        exposureTimeNs: Long?,
        focusDistance: Float?,
        wbKelvin: Float? = null,
        resetAll: Boolean = false,
    ) {
        cameraHandler.removeCallbacks(applyManualRunnable)
        pendingIso = iso
        pendingExposureNs = exposureTimeNs
        pendingFocus = focusDistance
        pendingWbKelvin = wbKelvin
        pendingResetAll = resetAll
        pendingIsAutoAe = resetAll || (iso == null && exposureTimeNs == null && focusDistance == null && wbKelvin == null)
        cameraHandler.post(applyManualRunnable)
    }

    private fun applyPendingManualControls() {
        val session = captureSession ?: return
        val builder = previewBuilder ?: return
        val chars = activeCharacteristics ?: return

        val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val supportsManual = caps.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR)
        val supportsManualPost = caps.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING)

        val iso = pendingIso
        val exposureTimeNs = pendingExposureNs
        val focusDistance = pendingFocus
        val wbKelvin = pendingWbKelvin

        if (pendingResetAll) {
            builder.set(CaptureRequest.CONTROL_MODE, CameraMetadata.CONTROL_MODE_AUTO)
            builder.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
            builder.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            builder.set(CaptureRequest.CONTROL_AWB_MODE, CameraMetadata.CONTROL_AWB_MODE_AUTO)
        } else {
            if (supportsManual && (iso != null || exposureTimeNs != null)) {
                builder.set(CaptureRequest.CONTROL_MODE, CameraMetadata.CONTROL_MODE_AUTO)
                builder.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)

                val isoRange = chars.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
                val targetIso = iso ?: lastAutoIso
                val clampedIso = if (isoRange != null) {
                    targetIso.coerceIn(isoRange.lower, isoRange.upper)
                } else {
                    targetIso
                }
                builder.set(CaptureRequest.SENSOR_SENSITIVITY, clampedIso)

                val expRange = chars.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
                val rawTargetExp = exposureTimeNs ?: maxOf(lastAutoExposureTimeNs, 16_666_666L)
                // A shutter longer than one frame would lower the recorded frame rate.
                val fpsFrameNs = recordingFps?.let { 1_000_000_000L / it }
                val wantedExp = if (fpsFrameNs != null) minOf(rawTargetExp, fpsFrameNs) else rawTargetExp
                val clampedExp = if (expRange != null) {
                    wantedExp.coerceIn(expRange.lower, expRange.upper)
                } else {
                    wantedExp
                }
                builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, clampedExp)

                val maxFrameDur = chars.get(CameraCharacteristics.SENSOR_INFO_MAX_FRAME_DURATION) ?: 100_000_000L
                val frameDur = maxOf(clampedExp, fpsFrameNs ?: 33_333_333L).coerceAtMost(maxFrameDur)
                builder.set(CaptureRequest.SENSOR_FRAME_DURATION, frameDur)
            }

            if (focusDistance != null) {
                val minFocus = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
                if (minFocus > 0f) {
                    builder.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
                    builder.set(CaptureRequest.LENS_FOCUS_DISTANCE, focusDistance.coerceIn(0f, minFocus))
                }
            }

            if (supportsManualPost && wbKelvin != null) {
                val gains = LumoraNativeBridge.nativeComputeWbGains(wbKelvin, 0f)
                if (gains.size >= 3) {
                    builder.set(CaptureRequest.CONTROL_AWB_MODE, CameraMetadata.CONTROL_AWB_MODE_OFF)
                    builder.set(
                        CaptureRequest.COLOR_CORRECTION_MODE,
                        CameraMetadata.COLOR_CORRECTION_MODE_TRANSFORM_MATRIX,
                    )
                    builder.set(
                        CaptureRequest.COLOR_CORRECTION_GAINS,
                        RggbChannelVector(gains[0], gains[1], gains[1], gains[2]),
                    )
                }
            }
        }
        runCatching {
            session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
        }
    }

    fun setLut(cubeText: String?, intensity: Float) {
        effects = effects.copy(lutCube = cubeText, lutIntensity = intensity)
        renderer?.updateLut(cubeText, intensity)
    }

    /** Changes only the strength, so a slider does not load the whole table again at every step. */
    fun setLutIntensity(intensity: Float) {
        if (effects.lutCube == null) return
        effects = effects.copy(lutIntensity = intensity)
        renderer?.setLutIntensity(intensity)
    }

    fun setAssists(
        focusPeaking: Boolean,
        zebras: Boolean,
        falseColor: Boolean = false,
        histogram: Boolean = false,
    ) {
        effects = effects.copy(
            focusPeaking = focusPeaking,
            zebras = zebras,
            falseColor = falseColor,
            histogram = histogram,
        )
        renderer?.setAssists(focusPeaking, zebras, falseColor, histogram)
    }

    fun setPortraitBokeh(enabled: Boolean) {
        effects = effects.copy(portraitBlur = enabled)
        renderer?.setPortraitBokeh(enabled)
    }

    fun setBeauty(settings: BeautySettings) {
        effects = effects.copy(beauty = settings)
        renderer?.setBeauty(settings)
    }

    /** Shows [png] over the picture and records it, or removes it when null. */
    fun setFrame(png: ByteArray?) {
        val frame = png?.let { android.graphics.BitmapFactory.decodeByteArray(it, 0, it.size) }
        effects = effects.copy(frame = frame)
        renderer?.setFrame(frame)
    }

    fun setFrameAspect(aspect: Float) {
        effects = effects.copy(frameAspect = aspect)
        renderer?.setFrameAspect(aspect)
    }

    fun setExposureEv(ev: Float) {
        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            val chars = activeCharacteristics ?: return@post
            val range = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE) ?: return@post
            val step = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toFloat() ?: 0.333f
            if (step <= 0f) return@post
            val index = (ev / step).toInt().coerceIn(range.lower, range.upper)
            builder.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
            builder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, index)
            runCatching {
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun setStabilization(enabled: Boolean) {
        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            val chars = activeCharacteristics ?: return@post

            val videoStabModes = chars.get(CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES)
                ?: IntArray(0)
            if (videoStabModes.contains(CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_ON)) {
                builder.set(
                    CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE,
                    if (enabled) CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_ON
                    else CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_OFF,
                )
            }
            val oisModes = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION)
                ?: IntArray(0)
            if (oisModes.contains(CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_ON)) {
                builder.set(
                    CaptureRequest.LENS_OPTICAL_STABILIZATION_MODE,
                    if (enabled) CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_ON
                    else CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_OFF,
                )
            }
            runCatching {
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun setExposureLock(locked: Boolean) {
        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            builder.set(CaptureRequest.CONTROL_AE_LOCK, locked)
            runCatching {
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun setFlashMode(mode: String) {
        activeFlashMode = mode
        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            val chars = activeCharacteristics ?: return@post
            if (chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) != true) return@post

            when (mode) {
                "torch" -> builder.set(CaptureRequest.FLASH_MODE, CameraMetadata.FLASH_MODE_TORCH)
                else -> builder.set(CaptureRequest.FLASH_MODE, CameraMetadata.FLASH_MODE_OFF)
            }
            runCatching {
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun setZoom(zoom: Float) {
        val totalZoom = zoom.coerceIn(1f, 50f)
        val chars = activeCharacteristics
        val maxHwZoom = chars?.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1f

        val hwZoom: Float
        val gpuZoom: Float
        if (totalZoom < 2.8f) {
            hwZoom = totalZoom.coerceIn(1f, maxOf(1f, maxHwZoom))
            gpuZoom = (totalZoom / hwZoom).coerceAtLeast(1f)
        } else {
            // Keep Camera2 at 1x wide so the GL PiP minimap shows the live 1x feed
            // while GPU zoom smoothly scales up to 50x.
            hwZoom = 1f
            gpuZoom = totalZoom
        }
        previewZoom = gpuZoom
        renderer?.setZoomState(digital = gpuZoom, total = totalZoom)

        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            val c = activeCharacteristics ?: return@post

            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.R) {
                builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, hwZoom)
            } else {
                val activeArray = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                    ?: return@post
                val cropW = (activeArray.width() / hwZoom).toInt()
                val cropH = (activeArray.height() / hwZoom).toInt()
                val left = (activeArray.width() - cropW) / 2
                val top = (activeArray.height() - cropH) / 2
                builder.set(
                    CaptureRequest.SCALER_CROP_REGION,
                    android.graphics.Rect(left, top, left + cropW, top + cropH),
                )
            }
            runCatching {
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun setFocusPoint(normX: Float, normY: Float) {
        effects = effects.copy(
            focusX = normX.coerceIn(0f, 1f),
            focusY = normY.coerceIn(0f, 1f),
        )
        renderer?.setFocusCenter(normX, normY)
        cameraHandler.post {
            val session = captureSession ?: return@post
            val builder = previewBuilder ?: return@post
            val chars = activeCharacteristics ?: return@post

            val activeArray = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                ?: return@post
            val maxAfRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
            val maxAeRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
            if (maxAfRegions <= 0 && maxAeRegions <= 0) return@post

            // With CONTROL_ZOOM_RATIO the array already means the zoomed picture. Older versions
            // zoom with a crop region, and positions stay relative to the whole sensor.
            val visible = builder.get(CaptureRequest.SCALER_CROP_REGION)
                ?.takeIf { Build.VERSION.SDK_INT < Build.VERSION_CODES.R }
                ?: android.graphics.Rect(0, 0, activeArray.width(), activeArray.height())
            val rect = FocusMapper.region(
                x = normX,
                y = normY,
                visible = visible,
                streamWidth = previewInputSize.width,
                streamHeight = previewInputSize.height,
                sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90,
                mirrored = chars.get(CameraCharacteristics.LENS_FACING) ==
                    CameraCharacteristics.LENS_FACING_FRONT,
                previewZoom = previewZoom,
            )
            val region = arrayOf(MeteringRectangle(rect, MeteringRectangle.METERING_WEIGHT_MAX - 1))

            if (maxAfRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AF_REGIONS, region)
                builder.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_AUTO)
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_START)
            }
            if (maxAeRegions > 0) {
                builder.set(CaptureRequest.CONTROL_AE_REGIONS, region)
            }

            runCatching {
                session.capture(builder.build(), previewCaptureCallback, cameraHandler)
                builder.set(CaptureRequest.CONTROL_AF_TRIGGER, CameraMetadata.CONTROL_AF_TRIGGER_IDLE)
                session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
            }
        }
    }

    fun capturePhoto(
        captureRaw: Boolean = false,
        onCaptured: (Map<String, Any>) -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val device = cameraDevice
        val session = captureSession
        val reader = imageReader
        val rawReader = rawImageReader
        val chars = activeCharacteristics
        if (recordingUsesOwnSession) {
            onError("RECORDING", "Stop recording before taking a photo.")
            return
        }
        if (device == null || session == null || reader == null || chars == null) {
            onError("NOT_READY", "Camera preview is not active.")
            return
        }

        if (captureRaw && rawReader != null) {
            val latch = CountDownLatch(3)
            var dngResult: TotalCaptureResult? = null
            var savedRawFile: File? = null
            var jpegBytes: ByteArray? = null
            val look = currentLook(chars)
            var imgW = 0
            var imgH = 0
            var capturedRawImage: android.media.Image? = null

            fun tryWriteDng() {
                val res = dngResult
                val img = capturedRawImage
                if (res != null && img != null) {
                    img.use {
                        if (imgW == 0) {
                            imgW = it.width
                            imgH = it.height
                        }
                        val outFile = File(context.filesDir, "lumora_${System.currentTimeMillis()}.dng")
                        DngCreator(chars, res).use { creator ->
                            FileOutputStream(outFile).use { fos ->
                                creator.writeImage(fos, it)
                            }
                        }
                        savedRawFile = outFile
                    }
                    capturedRawImage = null
                }
            }

            rawReader.setOnImageAvailableListener({ r ->
                capturedRawImage = r.acquireLatestImage()
                tryWriteDng()
                latch.countDown()
            }, cameraHandler)

            reader.setOnImageAvailableListener({ r ->
                val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                image.use {
                    val buffer = it.planes[0].buffer
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    jpegBytes = bytes
                }
                latch.countDown()
            }, cameraHandler)

            val captureBuilder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(rawReader.surface)
                addTarget(reader.surface)
                copyPreviewParamsToCaptureBuilder(this, chars)
                val sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
                set(CaptureRequest.JPEG_ORIENTATION, sensorOrientation)
                set(CaptureRequest.JPEG_QUALITY, 96.toByte())
            }
            session.capture(
                captureBuilder.build(),
                object : CameraCaptureSession.CaptureCallback() {
                    override fun onCaptureCompleted(
                        session: CameraCaptureSession,
                        request: CaptureRequest,
                        result: TotalCaptureResult,
                    ) {
                        dngResult = result
                        tryWriteDng()
                        latch.countDown()
                    }
                },
                cameraHandler,
            )

            Thread {
                latch.await(6, TimeUnit.SECONDS)
                val rawFile = savedRawFile
                val photo = jpegBytes?.let { savePhoto(it, look) }
                if (rawFile != null || photo != null) {
                    val primary = photo?.file ?: rawFile!!
                    onCaptured(
                        buildMap {
                            put("originalPath", primary.absolutePath)
                            if (rawFile != null) put("rawPath", rawFile.absolutePath)
                            put("width", photo?.width ?: imgW)
                            put("height", photo?.height ?: imgH)
                        },
                    )
                } else {
                    capturedRawImage?.close()
                    onError("CAPTURE_TIMEOUT", "Timed out waiting for RAW+JPEG image.")
                }
            }.start()
            return
        }

        val latch = CountDownLatch(1)
        var jpegBytes: ByteArray? = null
        val look = currentLook(chars)

        reader.setOnImageAvailableListener({ r ->
            val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
            image.use {
                val buffer = it.planes[0].buffer
                jpegBytes = ByteArray(buffer.remaining()).also(buffer::get)
            }
            latch.countDown()
        }, cameraHandler)

        try {
            val captureBuilder = device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(reader.surface)
                copyPreviewParamsToCaptureBuilder(this, chars)
                val sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
                set(CaptureRequest.JPEG_ORIENTATION, sensorOrientation)
                set(CaptureRequest.JPEG_QUALITY, 96.toByte())
            }
            session.capture(captureBuilder.build(), null, cameraHandler)
        } catch (err: Throwable) {
            onError("CAPTURE_ERROR", err.message ?: "Failed to submit still capture request.")
            return
        }

        Thread {
            latch.await(5, TimeUnit.SECONDS)
            val bytes = jpegBytes
            if (bytes != null) {
                // Off the camera thread: effects on a full-size photo take a moment.
                runCatching { savePhoto(bytes, look) }
                    .onSuccess { onCaptured(it.payload) }
                    .onFailure { onError("CAPTURE_ERROR", it.message ?: "Failed to save photo.") }
            } else {
                onError("CAPTURE_TIMEOUT", "Timed out waiting for still image.")
            }
        }.start()
    }

    fun captureBurst(
        mode: String = "night",
        count: Int = 3,
        onCaptured: (Map<String, Any>) -> Unit,
        onError: (String, String) -> Unit,
    ) {
        val device = cameraDevice
        val session = captureSession
        val reader = imageReader
        val chars = activeCharacteristics
        if (recordingUsesOwnSession) {
            onError("RECORDING", "Stop recording before taking a photo.")
            return
        }
        if (device == null || session == null || reader == null || chars == null) {
            onError("NOT_READY", "Camera preview is not active.")
            return
        }
        val frameCount = count.coerceIn(2, 5)
        val latch = CountDownLatch(frameCount)
        val capturedJpegs = mutableListOf<ByteArray>()
        val look = currentLook(chars)
        val listLock = Any()

        reader.setOnImageAvailableListener({ r ->
            val image = r.acquireNextImage() ?: return@setOnImageAvailableListener
            image.use {
                val buffer = it.planes[0].buffer
                val bytes = ByteArray(buffer.remaining())
                buffer.get(bytes)
                synchronized(listLock) {
                    if (capturedJpegs.size < frameCount) {
                        capturedJpegs.add(bytes)
                    }
                }
            }
            latch.countDown()
        }, cameraHandler)

        val isHdr = mode == "hdr"
        val evRange = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE)
        val evStep = chars.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toFloat() ?: 0.333f
        val hdrEvStops = listOf(-1.5f, 0.0f, 1.5f)
        val sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90

        val requests = try {
            (0 until frameCount).map { idx ->
                device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                    addTarget(reader.surface)
                    copyPreviewParamsToCaptureBuilder(this, chars)
                    set(CaptureRequest.JPEG_ORIENTATION, sensorOrientation)
                    set(CaptureRequest.JPEG_QUALITY, 96.toByte())
                    if (isHdr && evRange != null && evStep > 0f) {
                        val ev = hdrEvStops[idx % hdrEvStops.size]
                        val compIdx = (ev / evStep).toInt().coerceIn(evRange.lower, evRange.upper)
                        set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
                        set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, compIdx)
                    }
                }.build()
            }
        } catch (err: Throwable) {
            onError("BURST_ERROR", err.message ?: "Failed to build burst requests.")
            return
        }

        try {
            session.captureBurst(requests, null, cameraHandler)
        } catch (err: Throwable) {
            onError("BURST_ERROR", err.message ?: "Failed to submit burst capture.")
            return
        }

        Thread {
            latch.await(8, TimeUnit.SECONDS)
            val framesCopy = synchronized(listLock) { capturedJpegs.toList() }
            if (framesCopy.isEmpty()) {
                onError("CAPTURE_TIMEOUT", "Timed out waiting for burst frames.")
                return@Thread
            }
            runCatching {
                val bitmaps = framesCopy.mapNotNull(PhotoEffects::decodeUpright)
                if (bitmaps.isEmpty()) throw IllegalStateException("Failed to decode burst frames.")
                val w = bitmaps[0].width
                val h = bitmaps[0].height
                val rgbaArrays = bitmaps.map { bmp ->
                    val scaled = if (bmp.width != w || bmp.height != h) {
                        android.graphics.Bitmap.createScaledBitmap(bmp, w, h, true)
                    } else {
                        bmp
                    }
                    val buf = java.nio.ByteBuffer.allocate(w * h * 4)
                    scaled.copyPixelsToBuffer(buf)
                    if (scaled !== bmp) scaled.recycle()
                    bmp.recycle()
                    buf.array()
                }.toTypedArray()

                val dstRgba = ByteArray(w * h * 4)
                val fusedOk = LumoraNativeBridge.nativeFuseBurstRgba8(
                    rgbaArrays,
                    dstRgba,
                    w,
                    h,
                    isHdr,
                )
                val outBytes = if (fusedOk) dstRgba else rgbaArrays[0]
                val outBmp = android.graphics.Bitmap.createBitmap(
                    w,
                    h,
                    android.graphics.Bitmap.Config.ARGB_8888,
                )
                outBmp.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(outBytes))
                val outFile = File(context.filesDir, "lumora_${mode}_${System.currentTimeMillis()}.jpg")
                writeJpeg(PhotoEffects.apply(outBmp, look), outFile, framesCopy[0]).payload
            }.onSuccess { payload ->
                onCaptured(payload)
            }.onFailure { err ->
                onError("BURST_FUSION_ERROR", err.message ?: "Burst fusion failed.")
            }
        }.start()
    }

    private fun copyPreviewParamsToCaptureBuilder(
        target: CaptureRequest.Builder,
        chars: CameraCharacteristics,
    ) {
        val pb = previewBuilder
        if (pb != null) {
            pb.get(CaptureRequest.CONTROL_AE_MODE)?.let {
                target.set(CaptureRequest.CONTROL_AE_MODE, it)
            }
            pb.get(CaptureRequest.SENSOR_SENSITIVITY)?.let {
                target.set(CaptureRequest.SENSOR_SENSITIVITY, it)
            }
            pb.get(CaptureRequest.SENSOR_EXPOSURE_TIME)?.let {
                target.set(CaptureRequest.SENSOR_EXPOSURE_TIME, it)
            }
            pb.get(CaptureRequest.SENSOR_FRAME_DURATION)?.let {
                target.set(CaptureRequest.SENSOR_FRAME_DURATION, it)
            }
            pb.get(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION)?.let {
                target.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, it)
            }
            pb.get(CaptureRequest.CONTROL_AE_LOCK)?.let {
                target.set(CaptureRequest.CONTROL_AE_LOCK, it)
            }
            // Without these the photo would be exposed for the whole scene, not for the tap.
            pb.get(CaptureRequest.CONTROL_AE_REGIONS)?.let {
                target.set(CaptureRequest.CONTROL_AE_REGIONS, it)
            }
            pb.get(CaptureRequest.CONTROL_AF_REGIONS)?.let {
                target.set(CaptureRequest.CONTROL_AF_REGIONS, it)
            }
            pb.get(CaptureRequest.CONTROL_AF_MODE)?.let {
                target.set(CaptureRequest.CONTROL_AF_MODE, it)
            }
            pb.get(CaptureRequest.LENS_FOCUS_DISTANCE)?.let {
                target.set(CaptureRequest.LENS_FOCUS_DISTANCE, it)
            }
            pb.get(CaptureRequest.CONTROL_AWB_MODE)?.let {
                target.set(CaptureRequest.CONTROL_AWB_MODE, it)
            }
            pb.get(CaptureRequest.COLOR_CORRECTION_MODE)?.let {
                target.set(CaptureRequest.COLOR_CORRECTION_MODE, it)
            }
            pb.get(CaptureRequest.COLOR_CORRECTION_GAINS)?.let {
                target.set(CaptureRequest.COLOR_CORRECTION_GAINS, it)
            }
            pb.get(CaptureRequest.SCALER_CROP_REGION)?.let {
                target.set(CaptureRequest.SCALER_CROP_REGION, it)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                pb.get(CaptureRequest.CONTROL_ZOOM_RATIO)?.let {
                    target.set(CaptureRequest.CONTROL_ZOOM_RATIO, it)
                }
            }
        }
        val flashAvailable = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        if (flashAvailable) {
            when (activeFlashMode) {
                "torch" -> target.set(CaptureRequest.FLASH_MODE, CameraMetadata.FLASH_MODE_TORCH)
                "on" -> target.set(CaptureRequest.FLASH_MODE, CameraMetadata.FLASH_MODE_SINGLE)
                else -> target.set(CaptureRequest.FLASH_MODE, CameraMetadata.FLASH_MODE_OFF)
            }
        }
    }

    private class SavedPhoto(val file: File, val width: Int, val height: Int) {
        val payload: Map<String, Any>
            get() = mapOf(
                "originalPath" to file.absolutePath,
                "width" to width,
                "height" to height,
            )
    }

    /** The effects the preview shows now, in photo positions. */
    private fun currentLook(chars: CameraCharacteristics): PhotoLook {
        val now = effects
        // Android mirrors the front camera preview but not the photo.
        val mirrored = chars.get(CameraCharacteristics.LENS_FACING) ==
            CameraCharacteristics.LENS_FACING_FRONT
        return PhotoLook(
            beauty = now.beauty,
            portraitBlur = now.portraitBlur,
            focusX = if (mirrored) 1f - now.focusX else now.focusX,
            focusY = now.focusY,
            frameAspect = now.frameAspect,
            zoom = previewZoom,
            previewAspect = activeWidth.toFloat() / maxOf(1, activeHeight),
        )
    }

    /** Saves a camera JPEG with [look]. If the effects fail, the untouched photo is kept. */
    private fun savePhoto(jpeg: ByteArray, look: PhotoLook): SavedPhoto {
        val file = File(context.filesDir, "lumora_${System.currentTimeMillis()}.jpg")
        if (look.isNeeded) {
            try {
                val bitmap = checkNotNull(PhotoEffects.decodeUpright(jpeg)) { "Unreadable JPEG." }
                return writeJpeg(PhotoEffects.apply(bitmap, look), file, jpeg)
            } catch (err: Throwable) {
                // Includes running out of memory on very large photos.
                Log.e(TAG, "Photo effects failed; keeping the plain photo", err)
            }
        }
        file.writeBytes(jpeg)
        val size = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, size)
        val sideways = PhotoEffects.rotationDegrees(jpeg) % 180 != 0
        return SavedPhoto(
            file,
            if (sideways) size.outHeight else size.outWidth,
            if (sideways) size.outWidth else size.outHeight,
        )
    }

    private fun writeJpeg(
        bitmap: android.graphics.Bitmap,
        file: File,
        metadataSource: ByteArray,
    ): SavedPhoto {
        val saved = SavedPhoto(file, bitmap.width, bitmap.height)
        FileOutputStream(file).use {
            bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 96, it)
        }
        bitmap.recycle()
        PhotoEffects.copyMetadata(
            ExifInterface(ByteArrayInputStream(metadataSource)),
            file.absolutePath, saved.width, saved.height,
        )
        return saved
    }

    fun startRecording(
        width: Int = 1920,
        height: Int = 1080,
        fps: Int = 30,
        bitrate: Int = 16_000_000,
        muted: Boolean = false,
        useHevc: Boolean = false,
        onError: (String, String) -> Unit,
        onStarted: () -> Unit,
    ) {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO)
            != PackageManager.PERMISSION_GRANTED
        ) {
            onError("PERMISSION_DENIED", "Microphone permission is required for video recording.")
            return
        }
        val gl = renderer
        val chars = activeCharacteristics
        if (gl == null || chars == null || captureSession == null) {
            onError("NOT_READY", "Camera preview must be active before recording.")
            return
        }
        synchronized(recordLock) {
            if (videoRecorder != null) {
                onStarted()
                return
            }
            if (recordingStarting) {
                onError("BUSY", "Recording is already starting.")
                return
            }
            recordingStarting = true
            interruptedRecording = null
        }
        val generation = sessionGeneration
        val lossCount = synchronized(recordLock) { cameraLossCount }
        Thread {
            var recorder: VideoRecorder? = null
            try {
                val plan = VideoProfiles.resolve(
                    chars = chars,
                    requested = android.util.Size(maxOf(width, height), minOf(width, height)),
                    fps = fps,
                    useHevc = useHevc,
                    fallbackSize = previewInputSize,
                ) ?: throw UnsupportedOperationException(
                    "This camera cannot record ${minOf(width, height)}p at ${fps}fps " +
                        "in ${if (useHevc) "HEVC" else "H.264"}.",
                )
                configureForRecording(plan, gl, generation)
                val created = VideoRecorder(
                    context,
                    plan,
                    bitrate = bitrate,
                    portrait = activeHeight > activeWidth,
                    initialMuted = muted,
                    onAudioLevel = onAudioLevel,
                )
                val surface = created.start()
                recorder = created
                check(
                    gl.attachRecordingSurface(
                        surface,
                        created.encodeWidth,
                        created.encodeHeight,
                        created.rotated,
                        created::videoPtsNs,
                    ),
                ) { "Failed to connect the camera to the video encoder." }
                synchronized(recordLock) {
                    check(generation == sessionGeneration && lossCount == cameraLossCount) {
                        "Camera was closed."
                    }
                    videoRecorder = created
                    recordingStarting = false
                }
                onStarted()
            } catch (err: Throwable) {
                gl.detachRecordingSurface()
                recorder?.let { runCatching { it.stop() } }
                restorePreviewAfterRecording(generation)
                synchronized(recordLock) { recordingStarting = false }
                val code = if (err is UnsupportedOperationException) {
                    "UNSUPPORTED_VIDEO_CONFIG"
                } else {
                    "RECORD_ERROR"
                }
                onError(code, err.message ?: "Failed to start hardware video encoder.")
            }
        }.start()
    }

    /**
     * Makes the camera deliver frames at the recorded size and rate. A different size, or a
     * high frame rate, needs a session without the full-resolution photo streams.
     */
    private fun configureForRecording(plan: VideoPlan, gl: GlPreviewRenderer, generation: Long) {
        val ready = CountDownLatch(1)
        var failure: String? = null
        cameraHandler.post {
            val builder = previewBuilder
            val device = cameraDevice
            val surface = previewSurface
            if (generation != sessionGeneration || builder == null || device == null || surface == null) {
                failure = "Camera was closed."
                ready.countDown()
                return@post
            }
            recordingFps = plan.fps
            builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, plan.fpsRange)
            if (builder.get(CaptureRequest.CONTROL_AE_MODE) == CameraMetadata.CONTROL_AE_MODE_OFF) {
                val frameNs = 1_000_000_000L / plan.fps
                builder.get(CaptureRequest.SENSOR_EXPOSURE_TIME)?.let {
                    builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, minOf(it, frameNs))
                }
                builder.set(CaptureRequest.SENSOR_FRAME_DURATION, frameNs)
            }
            recordingUsesOwnSession = plan.size != previewInputSize || plan.fps > 30
            if (!recordingUsesOwnSession) {
                runCatching {
                    captureSession?.setRepeatingRequest(
                        builder.build(),
                        previewCaptureCallback,
                        cameraHandler,
                    )
                }.onFailure { failure = it.message ?: "Camera rejected the frame rate." }
                ready.countDown()
                return@post
            }
            gl.setInputSize(plan.size.width, plan.size.height)
            replaceSession(device, builder, listOf(surface), generation) { error ->
                failure = error
                ready.countDown()
            }
        }
        check(ready.await(5, TimeUnit.SECONDS)) { "Camera did not switch to video in time." }
        failure?.let { error(it) }
    }

    private fun restorePreviewAfterRecording(generation: Long) {
        cameraHandler.post {
            if (recordingFps == null) return@post
            val hadOwnSession = recordingUsesOwnSession
            if (generation != sessionGeneration) return@post
            resetRecordingRequest()
            val builder = previewBuilder ?: return@post
            val device = cameraDevice ?: return@post
            if (!hadOwnSession) {
                runCatching {
                    captureSession?.setRepeatingRequest(
                        builder.build(),
                        previewCaptureCallback,
                        cameraHandler,
                    )
                }
                return@post
            }
            renderer?.setInputSize(previewInputSize.width, previewInputSize.height)
            replaceSession(device, builder, previewTargets(), generation) { error ->
                if (error != null) handleCameraLost(device, generation, error)
            }
        }
    }

    /** Undoes the frame rate and shutter limits that [configureForRecording] applied. */
    private fun resetRecordingRequest() {
        if (recordingFps == null) return
        recordingFps = null
        recordingUsesOwnSession = false
        val builder = previewBuilder ?: return
        builder.set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, previewFrameRate?.current)
        if (builder.get(CaptureRequest.CONTROL_AE_MODE) == CameraMetadata.CONTROL_AE_MODE_OFF) {
            // Bring back a slow shutter that was shortened to hold the frame rate.
            applyPendingManualControls()
        }
    }

    /** Must run on [cameraHandler]. Calls [onDone] with null on success or an error message. */
    private fun replaceSession(
        device: CameraDevice,
        builder: CaptureRequest.Builder,
        targets: List<android.view.Surface>,
        generation: Long,
        onDone: (String?) -> Unit,
    ) {
        // A failed creation can both throw and call back; report only the first outcome.
        var reported = false
        val finish = { error: String? ->
            if (!reported) {
                reported = true
                onDone(error)
            }
        }
        val callback = object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(session: CameraCaptureSession) {
                if (generation != sessionGeneration) {
                    runCatching { session.close() }
                    finish("Camera was closed.")
                    return
                }
                captureSession = session
                val started = runCatching {
                    session.setRepeatingRequest(builder.build(), previewCaptureCallback, cameraHandler)
                }
                finish(started.exceptionOrNull()?.let { it.message ?: "Camera failed to start." })
            }

            override fun onConfigureFailed(session: CameraCaptureSession) {
                finish("Camera rejected this video configuration.")
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val config = SessionConfiguration(
                    SessionConfiguration.SESSION_REGULAR,
                    targets.map { OutputConfiguration(it) },
                    { cameraHandler.post(it) },
                    callback,
                )
                // Declaring the frame rate up front avoids a pipeline restart on the first frame.
                config.sessionParameters = builder.build()
                device.createCaptureSession(config)
            } else {
                @Suppress("DEPRECATION")
                device.createCaptureSession(targets, callback, cameraHandler)
            }
        } catch (err: Throwable) {
            finish(err.message ?: "Failed to create a camera session.")
        }
    }

    fun setRecordingMuted(muted: Boolean) {
        videoRecorder?.isMuted = muted
    }

    fun pauseRecording() {
        videoRecorder?.pause()
    }

    fun resumeRecording() {
        videoRecorder?.resume()
    }

    /** Blocks until the file is finalized. Throws if nothing playable was recorded. */
    fun stopRecording(): Map<String, Any> {
        val recorder = synchronized(recordLock) {
            val active = videoRecorder
            videoRecorder = null
            if (active == null) {
                val saved = interruptedRecording
                interruptedRecording = null
                return saved ?: throw IllegalStateException("No recording is active.")
            }
            active
        }
        renderer?.detachRecordingSurface()
        restorePreviewAfterRecording(sessionGeneration)
        val result = recorder.stop()
        val thumbPath = extractVideoThumbnail(result.path)
        return buildMap {
            put("path", result.path)
            put("durationMs", result.durationMs)
            put("width", result.width)
            put("height", result.height)
            put("fps", result.fps)
            put("droppedFrames", result.droppedFrames)
            put("codec", result.codec)
            if (thumbPath != null) put("thumbnailPath", thumbPath)
        }
    }

    /** Saves a recording cut off by the system so the next stop request still returns it. */
    private fun finishInterruptedRecording() {
        if (synchronized(recordLock) { videoRecorder } == null) return
        val saved = runCatching { stopRecording() }
            .onFailure { Log.e(TAG, "Interrupted recording could not be saved", it) }
            .getOrNull()
        synchronized(recordLock) { interruptedRecording = saved }
    }

    fun extractVideoThumbnail(videoPath: String): String? {
        if (videoPath.isEmpty() || !File(videoPath).exists()) return null
        val retriever = android.media.MediaMetadataRetriever()
        return try {
            retriever.setDataSource(videoPath)
            val frame = retriever.getFrameAtTime(0, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.frameAtTime
                ?: return null
            val maxDim = 480f
            val scale = minOf(maxDim / maxOf(1, frame.width), maxDim / maxOf(1, frame.height), 1f)
            val scaled = if (scale < 1f) {
                android.graphics.Bitmap.createScaledBitmap(
                    frame,
                    (frame.width * scale).toInt().coerceAtLeast(1),
                    (frame.height * scale).toInt().coerceAtLeast(1),
                    true,
                )
            } else {
                frame
            }
            val thumbFile = File(videoPath.removeSuffix(".mp4") + "_thumb.jpg")
            FileOutputStream(thumbFile).use { fos ->
                scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, fos)
            }
            if (scaled !== frame) scaled.recycle()
            frame.recycle()
            thumbFile.absolutePath
        } catch (_: Throwable) {
            null
        } finally {
            runCatching { retriever.release() }
        }
    }

    fun stopPreview() {
        synchronized(recordLock) { sessionGeneration++ }
        activeCameraId = null
        recovery.stop()
        finishInterruptedRecording()
        runCatching { captureSession?.close() }
        captureSession = null
        runCatching { cameraDevice?.close() }
        cameraDevice = null
        runCatching { imageReader?.close() }
        imageReader = null
        runCatching { rawImageReader?.close() }
        rawImageReader = null
        runCatching { renderer?.release() }
        renderer = null
        runCatching { textureEntry?.release() }
        textureEntry = null
        previewSurface = null
        previewBuilder = null
        recordingFps = null
        recordingUsesOwnSession = false
    }

    fun dispose() {
        stopPreview()
        cameraThread.quitSafely()
    }

    private companion object {
        const val TAG = "LumoraCamera2"
    }
}
