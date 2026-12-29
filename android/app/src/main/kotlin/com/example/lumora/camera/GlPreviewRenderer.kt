package com.example.lumora.camera

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt

/**
 * Zero-copy OpenGL ES 3.0 preview renderer.
 * Consumes frames from Camera2 via an OES SurfaceTexture and renders directly
 * into Flutter's SurfaceTextureEntry with optional 3D LUT color grading.
 */
class GlPreviewRenderer(
    private val outputSurfaceTexture: SurfaceTexture,
    private val inputWidth: Int,
    private val inputHeight: Int,
    /** The size the effects are measured in; see also [surfaceWidth]. */
    private val outputWidth: Int,
    private val outputHeight: Int,
    /** Most pixels across that the screen can show; drawing more only costs time. */
    screenWidth: Int = Int.MAX_VALUE,
) : SurfaceTexture.OnFrameAvailableListener {

    private val surfaceScale = minOf(1f, screenWidth.toFloat() / minOf(outputWidth, outputHeight))
    private val surfaceWidth = (outputWidth * surfaceScale).toInt() / 2 * 2
    private val surfaceHeight = (outputHeight * surfaceScale).toInt() / 2 * 2

    private val thread = HandlerThread("LumoraGlThread").apply { start() }
    private val handler = Handler(thread.looper)

    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglConfig: EGLConfig? = null
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var recordingEglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var recordingWidth = outputWidth
    private var recordingHeight = outputHeight
    private var recordingRotated = false
    private var recordingPts: ((Long) -> Long?)? = null

    private var program = 0
    private var vaoId = 0
    private var vboId = 0
    private var oesTexId = 0
    private var lutTexId = 0
    private var lutIntensity = 0f
    @Volatile
    private var focusPeakingEnabled = false
    @Volatile
    private var zebraEnabled = false
    @Volatile
    private var falseColorEnabled = false
    @Volatile
    private var histogramEnabled = false
    @Volatile
    private var portraitBokehEnabled = false
    @Volatile
    private var beauty = BeautySettings()
    @Volatile
    private var focusCenterX = 0.5f
    @Volatile
    private var focusCenterY = 0.5f
    @Volatile
    private var frameAspect = 0f // 0 = full, >0 = target width/height ratio
    @Volatile
    private var digitalZoom = 1f
    @Volatile
    private var totalZoom = 1f
    var onHistogramSample: ((FloatArray) -> Unit)? = null
    var onFaceVisible: ((Boolean) -> Unit)? = null

    private var uTexMatrixLoc = -1
    private var uFragTexMatrixLoc = -1
    private var uCameraTexLoc = -1
    private var uLutTexLoc = -1
    private var uLutIntensityLoc = -1
    private var uFocusPeakingLoc = -1
    private var uZebraLoc = -1
    private var uFalseColorLoc = -1
    private var uPortraitBokehLoc = -1
    private var beautyUniforms: BeautyUniforms? = null
    private var uFrameTexLoc = -1
    private var uFrameOnLoc = -1
    private var faceTexId = 0
    private var frameTexId = 0
    private var frameShown = false
    private var faces = FaceFrame.NONE
    private var follower: FaceFollower? = null
    private var faceInput: FaceInput? = null
    private var skinLayers: SkinLayers? = null
    private var uFocusCenterLoc = -1
    private var uFrameAspectLoc = -1
    private var uOutputAspectLoc = -1
    private var uDigitalZoomLoc = -1
    private var uRotatedLoc = -1
    private var uTotalZoomLoc = -1
    private var uShowPipLoc = -1
    private var uTexelSizeLoc = -1
    private var uScreenScaleLoc = -1
    private var uBlurSamplesLoc = -1
    private var lastHistTimeMs = 0L
    private val histReadBuffer: ByteBuffer = ByteBuffer.allocateDirect(32 * 32 * 4)

    private var inputSurfaceTexture: SurfaceTexture? = null
    private var inputSurface: Surface? = null
    private val texMatrix = FloatArray(16)

    @Volatile
    private var released = false

    fun initializeAndGetInputSurface(): Surface {
        val latch = CountDownLatch(1)
        var createdSurface: Surface? = null
        handler.post {
            runCatching {
                initEgl()
                initGl()
                outputSurfaceTexture.setDefaultBufferSize(surfaceWidth, surfaceHeight)
                val st = SurfaceTexture(oesTexId).apply {
                    setDefaultBufferSize(inputWidth, inputHeight)
                    setOnFrameAvailableListener(this@GlPreviewRenderer, handler)
                }
                inputSurfaceTexture = st
                createdSurface = Surface(st)
                inputSurface = createdSurface
            }
            latch.countDown()
        }
        latch.await(3, TimeUnit.SECONDS)
        return createdSurface ?: error("Failed to initialize GL input surface")
    }

    fun setLutIntensity(intensity: Float) {
        handler.post { lutIntensity = intensity.coerceIn(0f, 1f) }
    }

    fun updateLut(cubeText: String?, intensity: Float) {
        handler.post {
            if (released) return@post
            lutIntensity = intensity.coerceIn(0f, 1f)
            if (cubeText == null) {
                lutIntensity = 0f
                return@post
            }
            val packed = LumoraNativeBridge.nativeParseCubeLutRgba(cubeText) ?: return@post
            val size = packed[0].roundToInt()
            if (size < 2) return@post

            val voxelCount = size * size * size
            val bytes = ByteBuffer.allocateDirect(voxelCount * 4)
            for (i in 0 until voxelCount * 4) {
                val c = (packed[i + 1].coerceIn(0f, 1f) * 255f).roundToInt().toByte()
                bytes.put(c)
            }
            bytes.position(0)

            GLES30.glBindTexture(GLES30.GL_TEXTURE_3D, lutTexId)
            GLES30.glTexImage3D(
                GLES30.GL_TEXTURE_3D,
                0,
                GLES30.GL_RGBA8,
                size,
                size,
                size,
                0,
                GLES30.GL_RGBA,
                GLES30.GL_UNSIGNED_BYTE,
                bytes,
            )
        }
    }

    fun setAssists(
        focusPeaking: Boolean,
        zebras: Boolean,
        falseColor: Boolean = false,
        histogram: Boolean = false,
    ) {
        focusPeakingEnabled = focusPeaking
        zebraEnabled = zebras
        falseColorEnabled = falseColor
        histogramEnabled = histogram
    }

    fun setPortraitBokeh(enabled: Boolean) {
        portraitBokehEnabled = enabled
    }

    fun setBeauty(settings: BeautySettings) {
        beauty = settings
    }

    /** A picture laid over the framed area, or null for none. It is recorded too. */
    fun setFrame(frame: android.graphics.Bitmap?) {
        handler.post {
            if (released) return@post
            frameShown = frame != null
            if (frame != null) BeautyUniforms.upload(frameTexId, frame)
        }
    }

    /** Runs on the GL thread before a picture is drawn. */
    private fun followFaces() {
        if (!beauty.needsFace) {
            faces = FaceFrame.NONE
            return
        }
        val input = faceInput
            ?: FaceInput(outputWidth.toFloat() / maxOf(1, outputHeight)).also { faceInput = it }
        val follow = follower
            ?: FaceFollower(FaceTracker(), input.width, input.height).also { follower = it }
        val newest = input.update(follow, vaoId, oesTexId, texMatrix, digitalZoom)
        if ((newest.count > 0) != (faces.count > 0)) onFaceVisible?.invoke(newest.count > 0)
        if (newest.mask !== faces.mask) newest.mask?.let { BeautyUniforms.upload(faceTexId, it) }
        faces = newest
    }

    private fun splitSkin() {
        if (!beauty.needsLayers) return
        val scale = SkinLayers.SHORT_EDGE.toFloat() / minOf(outputWidth, outputHeight)
        val layers = skinLayers ?: SkinLayers(
            external = true, (outputWidth * scale).roundToInt(), (outputHeight * scale).roundToInt(),
        ).also { skinLayers = it }
        layers.update(vaoId, oesTexId, texMatrix, digitalZoom, flipY = true)
    }

    fun setFocusCenter(x: Float, y: Float) {
        focusCenterX = x.coerceIn(0f, 1f)
        focusCenterY = y.coerceIn(0f, 1f)
    }

    fun setFrameAspect(aspect: Float) {
        frameAspect = aspect
    }

    fun setZoomState(digital: Float, total: Float) {
        digitalZoom = digital.coerceIn(1f, 50f)
        totalZoom = total.coerceIn(1f, 50f)
    }

    /** Changes the camera frame size. Takes effect when the next capture session is created. */
    fun setInputSize(width: Int, height: Int) {
        inputSurfaceTexture?.setDefaultBufferSize(width, height)
    }

    /**
     * Starts drawing camera frames into [surface]. [ptsProvider] maps a camera timestamp
     * to the recorded one, or returns null to skip the frame.
     */
    fun attachRecordingSurface(
        surface: Surface,
        width: Int,
        height: Int,
        rotated: Boolean,
        ptsProvider: (Long) -> Long?,
    ): Boolean {
        val latch = CountDownLatch(1)
        var attached = false
        handler.post {
            destroyRecordingSurface()
            if (!released && eglConfig != null) {
                val created = EGL14.eglCreateWindowSurface(
                    eglDisplay,
                    eglConfig,
                    surface,
                    intArrayOf(EGL14.EGL_NONE),
                    0,
                )
                if (created != null && created != EGL14.EGL_NO_SURFACE) {
                    recordingEglSurface = created
                    recordingWidth = width
                    recordingHeight = height
                    recordingRotated = rotated
                    recordingPts = ptsProvider
                    attached = true
                }
            }
            latch.countDown()
        }
        return latch.await(2, TimeUnit.SECONDS) && attached
    }

    fun detachRecordingSurface() {
        val latch = CountDownLatch(1)
        val posted = handler.post {
            destroyRecordingSurface()
            latch.countDown()
        }
        if (posted) latch.await(2, TimeUnit.SECONDS)
    }

    private fun destroyRecordingSurface() {
        recordingPts = null
        if (recordingEglSurface != EGL14.EGL_NO_SURFACE) {
            EGL14.eglDestroySurface(eglDisplay, recordingEglSurface)
            recordingEglSurface = EGL14.EGL_NO_SURFACE
        }
    }

    override fun onFrameAvailable(surfaceTexture: SurfaceTexture) {
        if (released ||
            eglDisplay == EGL14.EGL_NO_DISPLAY ||
            eglSurface == EGL14.EGL_NO_SURFACE ||
            eglContext == EGL14.EGL_NO_CONTEXT
        ) {
            return
        }
        runCatching {
            surfaceTexture.updateTexImage()
            surfaceTexture.getTransformMatrix(texMatrix)
            followFaces()
            splitSkin()

            // The recording goes first so a slow preview never delays it.
            val recSurface = recordingEglSurface
            if (recSurface != EGL14.EGL_NO_SURFACE) {
                val ptsNs = recordingPts?.invoke(surfaceTexture.timestamp)
                if (ptsNs != null) recordFrame(recSurface, ptsNs)
            }

            drawQuad(applyAssists = true)
            if (histogramEnabled) {
                sampleHistogramIfDue()
            }
            EGL14.eglSwapBuffers(eglDisplay, eglSurface)
        }
    }

    private fun recordFrame(surface: EGLSurface, ptsNs: Long) {
        if (!EGL14.eglMakeCurrent(eglDisplay, surface, surface, eglContext)) return
        try {
            drawQuad(
                applyAssists = false,
                targetW = recordingWidth,
                targetH = recordingHeight,
                rotated = recordingRotated,
            )
            EGLExt.eglPresentationTimeANDROID(eglDisplay, surface, ptsNs)
            EGL14.eglSwapBuffers(eglDisplay, surface)
        } finally {
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
        }
    }

    private fun drawQuad(
        applyAssists: Boolean,
        targetW: Int = surfaceWidth,
        targetH: Int = surfaceHeight,
        rotated: Boolean = false,
    ) {
        GLES30.glViewport(0, 0, targetW, targetH)
        GLES30.glClearColor(0f, 0f, 0f, 1f)
        GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT)
        GLES30.glUseProgram(program)

        GLES30.glUniformMatrix4fv(uTexMatrixLoc, 1, false, texMatrix, 0)
        GLES30.glUniformMatrix4fv(uFragTexMatrixLoc, 1, false, texMatrix, 0)
        GLES30.glUniform1f(uLutIntensityLoc, lutIntensity)
        GLES30.glUniform1f(uFocusPeakingLoc, if (applyAssists && focusPeakingEnabled) 1f else 0f)
        GLES30.glUniform1f(uZebraLoc, if (applyAssists && zebraEnabled) 1f else 0f)
        GLES30.glUniform1f(uFalseColorLoc, if (applyAssists && falseColorEnabled) 1f else 0f)
        GLES30.glUniform1f(uPortraitBokehLoc, if (portraitBokehEnabled) 1f else 0f)
        beautyUniforms?.set(
            beauty, faces, outputWidth.toFloat() / maxOf(1, outputHeight), faceTexId,
            skinLayers?.texture.takeIf { beauty.needsLayers }, flipY = true,
        )
        GLES30.glActiveTexture(GLES30.GL_TEXTURE3)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, frameTexId)
        GLES30.glUniform1i(uFrameTexLoc, 3)
        GLES30.glUniform1f(uFrameOnLoc, if (frameShown) 1f else 0f)
        GLES30.glUniform2f(uFocusCenterLoc, focusCenterX, 1f - focusCenterY)
        GLES30.glUniform1f(uFrameAspectLoc, frameAspect)
        GLES30.glUniform1f(uRotatedLoc, if (rotated) 1f else 0f)
        GLES30.glUniform1f(uDigitalZoomLoc, digitalZoom)
        GLES30.glUniform1f(uTotalZoomLoc, totalZoom)
        GLES30.glUniform1f(uShowPipLoc, if (applyAssists && totalZoom >= 2.8f) 1f else 0f)
        GLES30.glUniform1f(
            uOutputAspectLoc,
            outputWidth.toFloat() / maxOf(1, outputHeight).toFloat(),
        )
        GLES30.glUniform2f(uScreenScaleLoc, 1f, 1f)
        GLES30.glUniform1i(uBlurSamplesLoc, PREVIEW_BLUR_SAMPLES)
        GLES30.glUniform2f(
            uTexelSizeLoc,
            1f / maxOf(1, outputWidth).toFloat(),
            1f / maxOf(1, outputHeight).toFloat(),
        )

        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTexId)
        GLES30.glUniform1i(uCameraTexLoc, 0)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_3D, lutTexId)
        GLES30.glUniform1i(uLutTexLoc, 1)

        GLES30.glBindVertexArray(vaoId)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
        GLES30.glBindVertexArray(0)
    }

    fun release() {
        if (released) return
        released = true
        follower?.close()
        val latch = CountDownLatch(1)
        handler.post {
            inputSurface?.release()
            inputSurfaceTexture?.release()
            if (oesTexId != 0) GLES30.glDeleteTextures(1, intArrayOf(oesTexId), 0)
            if (lutTexId != 0) GLES30.glDeleteTextures(1, intArrayOf(lutTexId), 0)
            if (vboId != 0) GLES30.glDeleteBuffers(1, intArrayOf(vboId), 0)
            if (vaoId != 0) GLES30.glDeleteVertexArrays(1, intArrayOf(vaoId), 0)
            if (program != 0) GLES30.glDeleteProgram(program)
            if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(
                    eglDisplay,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT,
                )
                if (eglSurface != EGL14.EGL_NO_SURFACE) {
                    EGL14.eglDestroySurface(eglDisplay, eglSurface)
                }
                if (eglContext != EGL14.EGL_NO_CONTEXT) {
                    EGL14.eglDestroyContext(eglDisplay, eglContext)
                }
                EGL14.eglTerminate(eglDisplay)
            }
            latch.countDown()
        }
        latch.await(2, TimeUnit.SECONDS)
        thread.quitSafely()
    }

    private fun initEgl() {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val version = IntArray(2)
        EGL14.eglInitialize(eglDisplay, version, 0, version, 1)

        val attribList = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, 0x0040, // EGL_OPENGL_ES3_BIT_KHR
            0x3142, 1, // EGL_RECORDABLE_ANDROID
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        EGL14.eglChooseConfig(eglDisplay, attribList, 0, configs, 0, 1, numConfigs, 0)
        if (numConfigs[0] == 0 || configs[0] == null) {
            val fallbackAttribs = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, 0x0040,
                EGL14.EGL_NONE,
            )
            EGL14.eglChooseConfig(eglDisplay, fallbackAttribs, 0, configs, 0, 1, numConfigs, 0)
        }
        val chosenConfig = configs[0] ?: error("No compatible EGLConfig found")
        eglConfig = chosenConfig

        val ctxAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
        eglContext = EGL14.eglCreateContext(
            eglDisplay,
            chosenConfig,
            EGL14.EGL_NO_CONTEXT,
            ctxAttribs,
            0,
        )
        eglSurface = EGL14.eglCreateWindowSurface(
            eglDisplay,
            chosenConfig,
            outputSurfaceTexture,
            intArrayOf(EGL14.EGL_NONE),
            0,
        )
        EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
    }

    private fun initGl() {
        program = linkProgram(FRAGMENT_SHADER)
        uTexMatrixLoc = GLES30.glGetUniformLocation(program, "uTexMatrix")
        uFragTexMatrixLoc = GLES30.glGetUniformLocation(program, "uFragTexMatrix")
        uCameraTexLoc = GLES30.glGetUniformLocation(program, "uCameraTex")
        uLutTexLoc = GLES30.glGetUniformLocation(program, "uLutTex")
        uLutIntensityLoc = GLES30.glGetUniformLocation(program, "uLutIntensity")
        uFocusPeakingLoc = GLES30.glGetUniformLocation(program, "uFocusPeaking")
        uZebraLoc = GLES30.glGetUniformLocation(program, "uZebra")
        uFalseColorLoc = GLES30.glGetUniformLocation(program, "uFalseColor")
        uPortraitBokehLoc = GLES30.glGetUniformLocation(program, "uPortraitBokeh")
        beautyUniforms = BeautyUniforms(program)
        uFrameTexLoc = GLES30.glGetUniformLocation(program, "uFrameTex")
        uFrameOnLoc = GLES30.glGetUniformLocation(program, "uFrameOn")
        uFocusCenterLoc = GLES30.glGetUniformLocation(program, "uFocusCenter")
        uFrameAspectLoc = GLES30.glGetUniformLocation(program, "uFrameAspect")
        uOutputAspectLoc = GLES30.glGetUniformLocation(program, "uOutputAspect")
        uDigitalZoomLoc = GLES30.glGetUniformLocation(program, "uDigitalZoom")
        uRotatedLoc = GLES30.glGetUniformLocation(program, "uRotated")
        uTotalZoomLoc = GLES30.glGetUniformLocation(program, "uTotalZoom")
        uShowPipLoc = GLES30.glGetUniformLocation(program, "uShowPip")
        uTexelSizeLoc = GLES30.glGetUniformLocation(program, "uTexelSize")
        uScreenScaleLoc = GLES30.glGetUniformLocation(program, "uScreenScale")
        uBlurSamplesLoc = GLES30.glGetUniformLocation(program, "uBlurSamples")

        val textures = IntArray(2)
        GLES30.glGenTextures(2, textures, 0)
        oesTexId = textures[0]
        lutTexId = textures[1]
        faceTexId = BeautyUniforms.newTexture()
        frameTexId = BeautyUniforms.newTexture()

        GLES30.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, oesTexId)
        GLES30.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES30.GL_TEXTURE_MIN_FILTER,
            GLES30.GL_LINEAR,
        )
        GLES30.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES30.GL_TEXTURE_MAG_FILTER,
            GLES30.GL_LINEAR,
        )

        GLES30.glBindTexture(GLES30.GL_TEXTURE_3D, lutTexId)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_3D, GLES30.GL_TEXTURE_WRAP_R, GLES30.GL_CLAMP_TO_EDGE)

        val quadCoords = floatArrayOf(
            -1f, -1f, 0f, 0f,
            1f, -1f, 1f, 0f,
            -1f, 1f, 0f, 1f,
            1f, 1f, 1f, 1f,
        )
        val buf: FloatBuffer = ByteBuffer.allocateDirect(quadCoords.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .put(quadCoords)
        buf.position(0)

        val vaos = IntArray(1)
        val vbos = IntArray(1)
        GLES30.glGenVertexArrays(1, vaos, 0)
        GLES30.glGenBuffers(1, vbos, 0)
        vaoId = vaos[0]
        vboId = vbos[0]

        GLES30.glBindVertexArray(vaoId)
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, vboId)
        GLES30.glBufferData(
            GLES30.GL_ARRAY_BUFFER,
            quadCoords.size * 4,
            buf,
            GLES30.GL_STATIC_DRAW,
        )
        GLES30.glEnableVertexAttribArray(0)
        GLES30.glVertexAttribPointer(0, 2, GLES30.GL_FLOAT, false, 16, 0)
        GLES30.glEnableVertexAttribArray(1)
        GLES30.glVertexAttribPointer(1, 2, GLES30.GL_FLOAT, false, 16, 8)
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, 0)
        GLES30.glBindVertexArray(0)
    }

    private fun sampleHistogramIfDue() {
        val cb = onHistogramSample ?: return
        val now = SystemClock.elapsedRealtime()
        if (now - lastHistTimeMs < 220L) return
        lastHistTimeMs = now

        val sampleSize = 32
        val startX = ((surfaceWidth - sampleSize) / 2).coerceAtLeast(0)
        val startY = ((surfaceHeight - sampleSize) / 2).coerceAtLeast(0)
        histReadBuffer.position(0)
        GLES30.glReadPixels(
            startX,
            startY,
            sampleSize,
            sampleSize,
            GLES30.GL_RGBA,
            GLES30.GL_UNSIGNED_BYTE,
            histReadBuffer,
        )
        val bins = FloatArray(32)
        histReadBuffer.position(0)
        var maxCount = 1f
        for (i in 0 until sampleSize * sampleSize) {
            val r = histReadBuffer.get().toInt() and 0xFF
            val g = histReadBuffer.get().toInt() and 0xFF
            val b = histReadBuffer.get().toInt() and 0xFF
            histReadBuffer.get()
            val lum = (0.2126f * r + 0.7152f * g + 0.0722f * b) / 255f
            val binIdx = (lum * 31f).toInt().coerceIn(0, 31)
            bins[binIdx] += 1f
            if (bins[binIdx] > maxCount) maxCount = bins[binIdx]
        }
        for (i in 0 until 32) {
            bins[i] = (bins[i] / maxCount).coerceIn(0f, 1f)
        }
        cb(bins)
    }

    companion object {
        /** Fewer than for photos, because the preview has to keep up with the camera. */
        private const val PREVIEW_BLUR_SAMPLES = 12

        /** Links the shared vertex shader with [fragmentSource] in the current GL context. */
        internal fun linkProgram(fragmentSource: String): Int =
            linkProgram(VERTEX_SHADER, fragmentSource)

        internal fun linkProgram(vertexSource: String, fragmentSource: String): Int {
            val shaders = listOf(
                GLES30.GL_VERTEX_SHADER to vertexSource,
                GLES30.GL_FRAGMENT_SHADER to fragmentSource,
            ).map { (type, source) ->
                GLES30.glCreateShader(type).also {
                    GLES30.glShaderSource(it, source)
                    GLES30.glCompileShader(it)
                }
            }
            val program = GLES30.glCreateProgram()
            shaders.forEach { GLES30.glAttachShader(program, it) }
            GLES30.glLinkProgram(program)
            val linked = IntArray(1)
            GLES30.glGetProgramiv(program, GLES30.GL_LINK_STATUS, linked, 0)
            check(linked[0] == GLES30.GL_TRUE) {
                "Camera shader failed: " + shaders.joinToString { GLES30.glGetShaderInfoLog(it) } +
                    GLES30.glGetProgramInfoLog(program)
            }
            shaders.forEach { GLES30.glDeleteShader(it) }
            return program
        }

        private const val VERTEX_SHADER = """#version 300 es
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aTexCoord;
uniform mat4 uTexMatrix;
uniform float uDigitalZoom;
uniform float uRotated;
out vec2 vTexCoord;
out vec2 vScreenCoord;
void main() {
  // Landscape-only encoders get the frame turned left; the MP4 rotation tag turns it back.
  vec2 pos = uRotated > 0.5 ? vec2(-aPos.y, aPos.x) : aPos;
  gl_Position = vec4(pos, 0.0, 1.0);
  vec2 zoomedCoord = ((aTexCoord - 0.5) / max(uDigitalZoom, 1.0)) + 0.5;
  vTexCoord = (uTexMatrix * vec4(zoomedCoord, 0.0, 1.0)).xy;
  vScreenCoord = aTexCoord;
}
"""

        private const val FRAGMENT_SHADER = """#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision mediump float;
precision mediump sampler3D;
uniform samplerExternalOES uCameraTex;
uniform sampler3D uLutTex;
uniform highp mat4 uFragTexMatrix;
uniform highp float uDigitalZoom;
uniform sampler2D uFaceTex;
uniform sampler2D uFrameTex;
uniform float uFrameOn;
uniform float uFlipY;
uniform int uFaceCount;
uniform float uMakeup;
// Five per face, as FaceSpace.values lists them.
uniform highp vec4 uFace[10];
uniform highp float uPictureAspect;
uniform sampler2D uSoftTex; // see SkinLayers
uniform float uLayers;
uniform vec4 uSkin;     // smooth, bright, rosy, brighten everything
uniform vec3 uDetail;   // acne, clarity, sharpen
uniform vec4 uCare;     // contour, teeth, dark circles, wrinkles
uniform vec4 uShapeA;   // slim, jaw, chin, eyes
uniform vec2 uShapeB;   // nose, lips
uniform vec4 uLipstick; // color, strength
uniform vec4 uBlush;
uniform vec4 uShadow;
uniform vec3 uLines;    // liner, brows, eye light
uniform float uLutIntensity;
uniform float uFocusPeaking;
uniform float uZebra;
uniform float uFalseColor;
uniform float uPortraitBokeh;
uniform vec2 uFocusCenter;
uniform float uFrameAspect;
uniform float uOutputAspect;
uniform float uTotalZoom;
uniform float uShowPip;
uniform highp vec2 uTexelSize;
uniform vec2 uScreenScale;
uniform int uBlurSamples;
in highp vec2 vTexCoord;
in highp vec2 vScreenCoord;
out vec4 fragColor;

float luma(vec3 c) {
  return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// A place in the picture, in the coordinates of a face: see FaceSpace.
highp vec2 inFace(int i, highp vec2 at) {
  highp vec2 d = (at - uFace[i * 5].xy) * vec2(uPictureAspect, 1.0);
  return vec2(dot(d, uFace[i * 5].zw), dot(d, uFace[i * 5 + 4].zw));
}

highp vec2 outOfFace(int i, highp vec2 p) {
  highp vec4 base = uFace[i * 5];
  highp vec2 down = uFace[i * 5 + 4].zw;
  highp vec2 d = vec2(p.x * down.y - p.y * base.w, p.y * base.z - p.x * down.x)
      / (base.z * down.y - base.w * down.x);
  return base.xy + d / vec2(uPictureAspect, 1.0);
}

// Pulls a round area towards or away from its middle, fading out at the rim.
highp vec2 pull(highp vec2 p, highp vec2 middle, highp vec2 size, highp vec2 amount) {
  highp vec2 d = p - middle;
  highp vec2 n = d / size;
  highp float inside = 1.0 - min(dot(n, n), 1.0);
  return p + d * amount * inside * inside;
}

// Where the reshaped picture takes its pixels from.
highp vec2 reshape(highp vec2 at) {
  highp vec2 start = at;
  for (int i = 0; i < uFaceCount; i++) {
    highp vec2 p = inFace(i, at);
    highp vec4 mouth = uFace[i * 5 + 3];
    highp float chin = mouth.w;
    if (abs(p.x) > 2.6 || p.y < -1.2 || p.y > chin + 0.8) continue;
    highp vec4 eyes = uFace[i * 5 + 1];
    highp vec4 nose = uFace[i * 5 + 2];
    highp vec4 edge = uFace[i * 5 + 4];
    highp float side = p.x < 0.0 ? p.x / edge.x : p.x / edge.y;
    // Strongest inside the cheeks and fading evenly outside, so the face changes more than what
    // is behind it and straight lines there stay calm.
    highp float ring = 1.0 - min(side * side / 2.89, 1.0);
    highp float across = ring * ring * 2.1;
    highp float below = 1.0 - smoothstep(chin, chin + 0.7, p.y);
    highp float cheeks = smoothstep(-0.45, 0.75, p.y) * below;
    highp float jaw = smoothstep(chin * 0.1, chin, p.y) * below;
    highp vec2 q = p;
    highp float narrow = 0.1 * uShapeA.x * cheeks + 0.12 * uShapeA.y * jaw;
    q.x *= 1.0 + narrow / (1.0 + 1.5 * narrow) * across;
    q.y += 0.1 * uShapeA.z * smoothstep(chin * 0.5, chin, p.y) * below * min(across, 1.0);
    highp vec2 eyeSize = vec2(nose.w * 2.0);
    q = pull(q, eyes.xy, eyeSize, vec2(-0.3 * uShapeA.w));
    q = pull(q, eyes.zw, eyeSize, vec2(-0.3 * uShapeA.w));
    q = pull(q, nose.xy, vec2(nose.z * 2.2, 0.45), vec2(0.4 * uShapeB.x, 0.0));
    q = pull(q, mouth.xy, vec2(mouth.z * 1.5, mouth.z * 1.1), vec2(-0.08, -0.3) * uShapeB.y);
    at = outOfFace(i, q);
  }
  // Nothing is known beyond the picture, so its rim stays where it is.
  highp vec2 rim = min(start, 1.0 - start);
  return mix(start, at, smoothstep(0.0, 0.08, min(rim.x, rim.y)));
}

// How much a color looks like skin, of any shade: judged by its hue, not by its brightness.
float skinness(vec3 c) {
  float warm = (c.r - c.b) / max(c.r, 0.02);
  return smoothstep(0.06, 0.22, warm) * (1.0 - smoothstep(0.72, 0.9, warm))
      * smoothstep(0.1, 0.22, luma(c)) * smoothstep(-0.04, 0.02, c.r - c.g);
}

// The eyes, brows and lips of the faces, which smoothing must leave alone.
float features(highp vec2 from) {
  float found = 0.0;
  for (int i = 0; i < uFaceCount; i++) {
    highp vec2 at = (inFace(i, from) - vec2(-1.4, -1.0)) / 2.8;
    if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) continue;
    at = vec2((at.x + float(i)) * 0.5, at.y * 0.25);
    vec3 lines = texture(uFaceTex, at + vec2(0.0, 0.25)).rgb;
    // Twice, a little apart, to take the lashes above and below the eye in as well.
    float above = texture(uFaceTex, at + vec2(0.0, 0.258)).b;
    float under = texture(uFaceTex, at + vec2(0.0, 0.242)).b;
    float eye = max(lines.b, max(above, under));
    found = max(found, max(max(eye, lines.r), max(lines.g * 0.8, texture(uFaceTex, at).r * 0.7)));
  }
  return smoothstep(0.0, 0.6, found);
}

// Removes what the skin should not have: spots, dark circles, lines. Teeth and contour too.
vec3 retouch(vec3 color, highp vec2 p, highp vec2 from, vec4 soft, int i) {
  highp vec2 at = (p - vec2(-1.4, -1.0)) / 2.8;
  if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) return color;
  at = vec2((at.x + float(i)) * 0.5, at.y * 0.25);
  vec3 zones = texture(uFaceTex, at + vec2(0.0, 0.5)).rgb;
  vec3 form = texture(uFaceTex, at + vec2(0.0, 0.75)).rgb;
  if (uLayers > 0.5) {
    // Beards and brows are full of detail; spots and lines sit on otherwise calm skin.
    float calm = 1.0 - smoothstep(0.35, 0.65, soft.a);
    vec3 wide = textureLod(uSoftTex, from, 2.2).rgb;
    float darker = luma(wide) - luma(color);
    if (uDetail.x > 0.01) {
      float redder = (color.r - color.g) - (wide.r - wide.g);
      float spot = smoothstep(0.012, 0.05, max(darker, redder)) * (1.0 - smoothstep(0.25, 0.4, darker));
      color = mix(color, wide, spot * calm * form.b * uDetail.x * 0.9);
    }
    if (uCare.w > 0.01) {
      float line = max(luma(wide) - luma(color), 0.0);
      line *= 1.0 - smoothstep(0.18, 0.32, line);
      color += wide / max(luma(wide), 0.05) * line * zones.g * calm * uCare.w * 0.85;
    }
    if (uCare.z > 0.01) {
      // Lifts the skin under each eye to the tone of the cheek below it.
      highp vec4 eyes = uFace[i * 5 + 1];
      highp vec2 eye = p.x < (eyes.x + eyes.z) * 0.5 ? eyes.xy : eyes.zw;
      vec3 cheek = textureLod(uSoftTex, outOfFace(i, eye + vec2(0.0, 0.48)), 3.0).rgb;
      vec3 here = textureLod(uSoftTex, from, 1.0).rgb;
      vec3 gain = clamp(cheek / max(here, vec3(0.04)), 1.0, 1.6);
      color *= mix(vec3(1.0), gain, zones.r * uCare.z * 0.8);
    }
  }
  if (uCare.y > 0.01) {
    float light = luma(color);
    float tooth = zones.b * smoothstep(0.2, 0.42, light) * (1.0 - smoothstep(0.14, 0.32, color.r - color.g));
    vec3 white = mix(vec3(light), color, 0.35);
    white += white * (1.0 - white) * 0.7;
    color = mix(color, white, tooth * uCare.y);
  }
  color += color * (1.0 - color) * form.r * form.b * uCare.x * 0.55;
  color *= 1.0 - form.g * form.b * uCare.x * 0.22 * vec3(0.85, 1.0, 1.05);
  return color;
}

vec3 makeup(vec3 color, highp vec2 p, vec4 soft, int i) {
  highp vec2 at = (p - vec2(-1.4, -1.0)) / 2.8;
  if (at.x <= 0.0 || at.x >= 1.0 || at.y <= 0.0 || at.y >= 1.0) return color;
  at = vec2((at.x + float(i)) * 0.5, at.y * 0.25);
  vec3 areas = texture(uFaceTex, at).rgb;
  vec3 lines = texture(uFaceTex, at + vec2(0.0, 0.25)).rgb;
  float light = luma(color);
  // Not beyond the outline of the face.
  areas.g *= smoothstep(0.1, 0.6, texture(uFaceTex, at + vec2(0.0, 0.75)).b);
  // The skin's own light and shade stay visible through the color, and in a dark room
  // the color is dark too.
  color = mix(color, uBlush.rgb * 1.15 * pow(light, 0.6), areas.g * uBlush.a * 0.4);
  color = mix(color, uShadow.rgb * (0.15 + 0.95 * light), areas.b * uShadow.a * 0.6);
  // A narrower edge than the soft picture has, so color stays off the skin.
  areas.r = smoothstep(0.18, 0.68, areas.r);
  color = mix(color, uLipstick.rgb * 1.6 * pow(light, 0.75), areas.r * uLipstick.a * 0.75);
  // Lighter or darker than its surroundings, where those are known.
  float stands = uLayers > 0.5 ? light - luma(soft.rgb) : 0.0;
  // Only the white of the eye and its sparkle; the iris keeps its color, and haze stays haze.
  float white = smoothstep(0.18, 0.5, light) * (uLayers > 0.5 ? smoothstep(-0.03, 0.05, stands) : 1.0);
  color += color * (1.0 - color) * lines.b * uLines.z * white;
  // Mostly the hairs themselves, so a brow does not turn into a painted bar.
  color *= 1.0 - 0.55 * lines.g * uLines.y * (0.4 + 0.6 * smoothstep(0.01, 0.07, -stands));
  color = mix(color, vec3(0.05, 0.03, 0.03), lines.r * uLines.x * 0.9);
  return color;
}

void main() {
  // Live 1x Wide Picture-in-Picture Minimap in top-right when zoomed >= 2.8x
  if (uShowPip > 0.5 &&
      vScreenCoord.x >= 0.70 && vScreenCoord.x <= 0.95 &&
      vScreenCoord.y >= 0.65 && vScreenCoord.y <= 0.87) {
    vec2 pipUv = vec2((vScreenCoord.x - 0.70) / 0.25, (vScreenCoord.y - 0.65) / 0.22);
    float borderX = (vScreenCoord.x < 0.704 || vScreenCoord.x > 0.946) ? 1.0 : 0.0;
    float borderY = (vScreenCoord.y < 0.654 || vScreenCoord.y > 0.866) ? 1.0 : 0.0;
    if (borderX > 0.5 || borderY > 0.5) {
      fragColor = vec4(1.0, 1.0, 1.0, 0.9);
      return;
    }
    vec2 wideCoord = (uFragTexMatrix * vec4(pipUv, 0.0, 1.0)).xy;
    vec3 pipColor = texture(uCameraTex, wideCoord).rgb;
    float halfBox = clamp(0.5 / max(uTotalZoom, 1.0), 0.025, 0.45);
    vec2 distC = abs(pipUv - vec2(0.5, 0.5));
    bool onTargetBox =
        (distC.x <= halfBox && distC.y <= halfBox) &&
        (distC.x >= halfBox - 0.025 || distC.y >= halfBox - 0.025);
    if (onTargetBox) {
      pipColor = vec3(0.95, 0.82, 0.48);
    }
    fragColor = vec4(pipColor, 1.0);
    return;
  }

  if (uFrameAspect > 0.05) {
    if (uFrameAspect > uOutputAspect) {
      float targetH = uOutputAspect / uFrameAspect;
      float marginY = (1.0 - targetH) * 0.5;
      if (vScreenCoord.y < marginY || vScreenCoord.y > 1.0 - marginY) {
        fragColor = vec4(0.0, 0.0, 0.0, 1.0);
        return;
      }
    } else {
      float targetW = uFrameAspect / uOutputAspect;
      float marginX = (1.0 - targetW) * 0.5;
      if (vScreenCoord.x < marginX || vScreenCoord.x > 1.0 - marginX) {
        fragColor = vec4(0.0, 0.0, 0.0, 1.0);
        return;
      }
    }
  }

  // Offsets on screen, turned into offsets in the camera texture.
  highp vec2 stepX = uFragTexMatrix[0].xy / max(uDigitalZoom, 1.0);
  highp vec2 stepY = uFragTexMatrix[1].xy / max(uDigitalZoom, 1.0);
  highp vec2 topDown = uFlipY > 0.5 ? vec2(vScreenCoord.x, 1.0 - vScreenCoord.y) : vScreenCoord;
  highp vec2 from = uFaceCount > 0 ? reshape(topDown) : topDown;
  highp vec2 moved = from - topDown;
  if (uFlipY > 0.5) moved.y = -moved.y;
  highp vec2 texAt = vTexCoord + stepX * moved.x + stepY * moved.y;
  stepX *= uTexelSize.x;
  stepY *= uTexelSize.y;

  vec3 color = texture(uCameraTex, texAt).rgb;

  if (uPortraitBokeh > 0.5) {
    float dist = distance((vScreenCoord - 0.5) * uScreenScale + 0.5, uFocusCenter);
    float blurAmount = smoothstep(0.18, 0.48, dist);
    if (blurAmount > 0.01) {
      // An even spiral of samples gives a round, soft blur without visible copies.
      vec3 acc = color;
      for (int i = 1; i <= uBlurSamples; i++) {
        highp float angle = float(i) * 2.39996;
        highp float radius = 12.0 * blurAmount * sqrt(float(i) / float(uBlurSamples));
        acc += texture(uCameraTex,
            texAt + (stepX * cos(angle) + stepY * sin(angle)) * radius).rgb;
      }
      color = acc / float(uBlurSamples + 1);
    }
  }

  vec4 soft = uLayers > 0.5 ? texture(uSoftTex, from) : vec4(color, 0.0);
  float skin = uLayers > 0.5 ? skinness(soft.rgb) : 0.0;
  vec3 fine = vec3(0.0);
  if (uDetail.z > 0.01) {
    fine = color - 0.25 * (texture(uCameraTex, texAt - stepX).rgb + texture(uCameraTex, texAt + stepX).rgb
        + texture(uCameraTex, texAt - stepY).rgb + texture(uCameraTex, texAt + stepY).rgb);
  }
  if (uMakeup > 0.5) {
    for (int i = 0; i < uFaceCount; i++) color = retouch(color, inFace(i, from), from, soft, i);
  }
  if (uSkin.x > 0.01) {
    // Replaces calm skin by its tone. Outlines, lashes and hair keep their detail, and a little
    // of the skin's own texture stays, so it never looks like plastic.
    // Outlines are found twice: by the detail around, and by how far this pixel is from its tone.
    vec3 off = abs(color - soft.rgb);
    float keep = max(smoothstep(0.035, 0.1, soft.a), smoothstep(0.04, 0.16, max(off.r, max(off.g, off.b))));
    keep = max(keep, 0.12);
    // Blotches are wider than the soft layer; where all around is calm, an even wider tone goes in.
    vec4 wide = textureLod(uSoftTex, from, 3.0);
    // Hair and features close by would bleed into it.
    float around = max(max(soft.a, wide.a), textureLod(uSoftTex, from, 4.0).a);
    vec3 gap = abs(wide.rgb - soft.rgb);
    vec3 tone = mix(soft.rgb, wide.rgb, 0.75 * (1.0 - smoothstep(0.03, 0.07, around))
        * (1.0 - smoothstep(0.05, 0.12, max(gap.r, max(gap.g, gap.b)))));
    float calm = uMakeup > 0.5 ? 1.0 - 0.85 * features(from) : 1.0;
    color = mix(color, tone + (color - soft.rgb) * keep, skin * uSkin.x * calm);
  }
  if (uDetail.y > 0.01) {
    float light = luma(color);
    float local = light - luma(textureLod(uSoftTex, from, 1.0).rgb);
    color += clamp(local, -0.09, 0.09) * uDetail.y * (1.0 - pow(abs(2.0 * light - 1.0), 3.0));
  }
  // Skin that was just smoothed must not get its grain back.
  color += clamp(fine, -0.12, 0.12) * uDetail.z * 1.6 * (1.0 - 0.75 * skin * uSkin.x);
  if (uSkin.z > 0.01) {
    vec3 pink = color * vec3(1.02, 0.965, 0.995) + vec3(0.014, 0.0, 0.012);
    color = mix(color, pink, skin * uSkin.z);
  }
  if (uSkin.y > 0.01) {
    // A curve that lifts the middle and leaves black and white where they are.
    vec3 lifted = log(1.0 + clamp(color, 0.0, 1.0) * 2.2) / log(3.2);
    lifted = mix(vec3(luma(lifted)), lifted, 0.94) * vec3(1.0, 0.995, 1.02);
    color = mix(color, lifted, uSkin.y * max(skin, uSkin.w));
  }
  color = clamp(color, 0.0, 1.0);

  if (uMakeup > 0.5) {
    for (int i = 0; i < uFaceCount; i++) color = makeup(color, inFace(i, from), soft, i);
  }

  if (uLutIntensity > 0.001) {
    // The table's first and last entries sit half a texel in from the edges.
    float lutSize = float(textureSize(uLutTex, 0).x);
    vec3 at = (clamp(color, 0.0, 1.0) * (lutSize - 1.0) + 0.5) / lutSize;
    vec3 graded = texture(uLutTex, at).rgb;
    color = mix(color, graded, uLutIntensity);
  }
  if (uFrameOn > 0.5) {
    vec2 visible = uFrameAspect > 0.05
        ? min(vec2(uFrameAspect / uOutputAspect, uOutputAspect / uFrameAspect), vec2(1.0))
        : vec2(1.0);
    vec4 frame = texture(uFrameTex, (topDown - 0.5) / visible + 0.5);
    color = frame.rgb + color * (1.0 - frame.a);
  }
  if (uFocusPeaking > 0.5) {
    float lL = luma(texture(uCameraTex, vTexCoord - vec2(uTexelSize.x, 0.0)).rgb);
    float lR = luma(texture(uCameraTex, vTexCoord + vec2(uTexelSize.x, 0.0)).rgb);
    float lU = luma(texture(uCameraTex, vTexCoord + vec2(0.0, uTexelSize.y)).rgb);
    float lD = luma(texture(uCameraTex, vTexCoord - vec2(0.0, uTexelSize.y)).rgb);
    float edge = abs(lR - lL) + abs(lU - lD);
    if (edge > 0.20) {
      color = mix(color, vec3(0.84, 0.72, 0.47), clamp((edge - 0.20) * 3.0, 0.35, 0.95));
    }
  }
  if (uFalseColor > 0.5) {
    float lum = luma(color);
    if (lum < 0.05) {
      color = vec3(0.32, 0.14, 0.68);
    } else if (lum < 0.20) {
      color = vec3(0.10, 0.62, 0.88);
    } else if (lum >= 0.40 && lum <= 0.58) {
      color = vec3(0.16, 0.78, 0.42);
    } else if (lum > 0.78 && lum <= 0.94) {
      color = vec3(0.95, 0.80, 0.22);
    } else if (lum > 0.94) {
      color = vec3(0.96, 0.22, 0.22);
    } else {
      color = vec3(lum);
    }
  }
  if (uZebra > 0.5) {
    float lum = luma(color);
    if (lum > 0.94) {
      float stripe = step(0.5, fract((gl_FragCoord.x + gl_FragCoord.y) * 0.06));
      color = mix(color, vec3(1.0, 0.32, 0.32), stripe * 0.65);
    }
  }
  fragColor = vec4(color, 1.0);
}
"""

        /** The same effects for an ordinary picture instead of a camera stream. */
        internal val PHOTO_FRAGMENT_SHADER = FRAGMENT_SHADER
            .replace("#extension GL_OES_EGL_image_external_essl3 : require\n", "")
            .replace("samplerExternalOES", "sampler2D")
    }
}
