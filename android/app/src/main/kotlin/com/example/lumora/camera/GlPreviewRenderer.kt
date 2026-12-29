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
    private val outputWidth: Int,
    private val outputHeight: Int,
) : SurfaceTexture.OnFrameAvailableListener {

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
    private var beautyLevel = 0f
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

    private var uTexMatrixLoc = -1
    private var uFragTexMatrixLoc = -1
    private var uCameraTexLoc = -1
    private var uLutTexLoc = -1
    private var uLutIntensityLoc = -1
    private var uFocusPeakingLoc = -1
    private var uZebraLoc = -1
    private var uFalseColorLoc = -1
    private var uPortraitBokehLoc = -1
    private var uBeautyLevelLoc = -1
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
                outputSurfaceTexture.setDefaultBufferSize(outputWidth, outputHeight)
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

    fun setBeautyLevel(level: Float) {
        beautyLevel = level.coerceIn(0f, 1f)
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
        targetW: Int = outputWidth,
        targetH: Int = outputHeight,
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
        GLES30.glUniform1f(uBeautyLevelLoc, beautyLevel)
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
        uBeautyLevelLoc = GLES30.glGetUniformLocation(program, "uBeautyLevel")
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
        val startX = ((outputWidth - sampleSize) / 2).coerceAtLeast(0)
        val startY = ((outputHeight - sampleSize) / 2).coerceAtLeast(0)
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
        internal fun linkProgram(fragmentSource: String): Int {
            val shaders = listOf(
                GLES30.GL_VERTEX_SHADER to VERTEX_SHADER,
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
uniform mat4 uFragTexMatrix;
uniform float uLutIntensity;
uniform float uFocusPeaking;
uniform float uZebra;
uniform float uFalseColor;
uniform float uPortraitBokeh;
uniform float uBeautyLevel;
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

  vec4 base = texture(uCameraTex, vTexCoord);
  vec3 color = base.rgb;

  if (uPortraitBokeh > 0.5) {
    float dist = distance((vScreenCoord - 0.5) * uScreenScale + 0.5, uFocusCenter);
    float blurAmount = smoothstep(0.18, 0.48, dist);
    if (blurAmount > 0.01) {
      // An even spiral of samples gives a round, soft blur without visible copies.
      vec3 acc = color;
      for (int i = 1; i <= uBlurSamples; i++) {
        highp float angle = float(i) * 2.39996;
        highp float radius = 12.0 * blurAmount * sqrt(float(i) / float(uBlurSamples));
        acc += texture(uCameraTex, vTexCoord + vec2(cos(angle), sin(angle)) * radius * uTexelSize).rgb;
      }
      color = acc / float(uBlurSamples + 1);
    }
  }

  if (uBeautyLevel > 0.01) {
    highp vec2 bStep = uTexelSize * 2.2;
    vec3 s0 = texture(uCameraTex, vTexCoord + vec2(bStep.x, 0.0)).rgb;
    vec3 s1 = texture(uCameraTex, vTexCoord - vec2(bStep.x, 0.0)).rgb;
    vec3 s2 = texture(uCameraTex, vTexCoord + vec2(0.0, bStep.y)).rgb;
    vec3 s3 = texture(uCameraTex, vTexCoord - vec2(0.0, bStep.y)).rgb;
    float cL = luma(color);
    float w0 = exp(-abs(luma(s0) - cL) * 18.0);
    float w1 = exp(-abs(luma(s1) - cL) * 18.0);
    float w2 = exp(-abs(luma(s2) - cL) * 18.0);
    float w3 = exp(-abs(luma(s3) - cL) * 18.0);
    vec3 smoothColor = (color + s0 * w0 + s1 * w1 + s2 * w2 + s3 * w3) / (1.0 + w0 + w1 + w2 + w3);
    float skinWeight = smoothstep(0.01, 0.14, color.r - color.b) * smoothstep(0.15, 0.45, cL);
    color = mix(color, smoothColor + vec3(0.03 * uBeautyLevel), uBeautyLevel * (0.35 + 0.65 * skinWeight));
  }

  if (uLutIntensity > 0.001) {
    // The table's first and last entries sit half a texel in from the edges.
    float lutSize = float(textureSize(uLutTex, 0).x);
    vec3 at = (clamp(color, 0.0, 1.0) * (lutSize - 1.0) + 0.5) / lutSize;
    vec3 graded = texture(uLutTex, at).rgb;
    color = mix(color, graded, uLutIntensity);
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
