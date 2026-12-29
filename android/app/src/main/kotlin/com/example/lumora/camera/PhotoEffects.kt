package com.example.lumora.camera

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.opengl.GLUtils
import java.io.ByteArrayInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** What the preview showed when the photo was taken. */
data class PhotoLook(
    val beauty: BeautySettings = BeautySettings(),
    val portraitBlur: Boolean = false,
    /** Subject position in the photo, from the top left. */
    val focusX: Float = 0.5f,
    val focusY: Float = 0.5f,
    /** Width / height to crop to, or 0 for the full picture. */
    val frameAspect: Float = 0f,
    /** Zoom that only the preview applied, so the photo still has to be cropped. */
    val zoom: Float = 1f,
    val previewAspect: Float = 9f / 16f,
) {
    val needsShader get() = beauty.isOn || portraitBlur
    val isNeeded get() = needsShader || frameAspect > 0.05f || zoom > 1.05f
}

/** Gives full-size photos the skin smoothing, portrait blur, zoom and framing of the preview. */
object PhotoEffects {
    /** Preview size the effect strengths are tuned for; photos scale with it. */
    private const val REFERENCE_SHORT = 1080f
    private const val REFERENCE_LONG = 1920f
    private const val BLUR_SAMPLES = 32

    /** Decodes a camera JPEG upright. Some cameras only tag the rotation instead of applying it. */
    fun decodeUpright(jpeg: ByteArray): Bitmap? {
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val bitmap = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, options) ?: return null
        val degrees = rotationDegrees(jpeg)
        if (degrees == 0) return bitmap
        val matrix = Matrix().apply { postRotate(degrees.toFloat()) }
        return replace(bitmap) {
            Bitmap.createBitmap(it, 0, 0, it.width, it.height, matrix, true)
        }
    }

    fun rotationDegrees(jpeg: ByteArray): Int =
        runCatching { rotationDegrees(ExifInterface(ByteArrayInputStream(jpeg))) }.getOrDefault(0)

    fun rotationDegrees(exif: ExifInterface): Int {
        val orientation = exif.getAttributeInt(
            ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL,
        )
        return when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
    }

    /** Copies the camera details to a photo whose pixels are already upright. */
    fun copyMetadata(source: ExifInterface, destPath: String, width: Int, height: Int) {
        runCatching {
            val dst = ExifInterface(destPath)
            for (tag in METADATA_TAGS) {
                source.getAttribute(tag)?.let { dst.setAttribute(tag, it) }
            }
            dst.setAttribute(ExifInterface.TAG_IMAGE_WIDTH, width.toString())
            dst.setAttribute(ExifInterface.TAG_IMAGE_LENGTH, height.toString())
            dst.setAttribute(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString(),
            )
            dst.saveAttributes()
        }
    }

    private val METADATA_TAGS = arrayOf(
        ExifInterface.TAG_MAKE,
        ExifInterface.TAG_MODEL,
        ExifInterface.TAG_DATETIME,
        ExifInterface.TAG_DATETIME_ORIGINAL,
        ExifInterface.TAG_EXPOSURE_TIME,
        ExifInterface.TAG_F_NUMBER,
        ExifInterface.TAG_ISO_SPEED_RATINGS,
        ExifInterface.TAG_FOCAL_LENGTH,
        ExifInterface.TAG_WHITE_BALANCE,
        ExifInterface.TAG_FLASH,
        ExifInterface.TAG_APERTURE_VALUE,
        ExifInterface.TAG_SHUTTER_SPEED_VALUE,
    )

    /** Returns the finished picture and recycles [source] if that is a different bitmap. */
    fun apply(source: Bitmap, look: PhotoLook): Bitmap {
        // The preview zooms before it draws the effects and frames the result last.
        var picture = source
        if (look.zoom > 1.05f) {
            picture = replace(picture) {
                cropCenter(it, (it.width / look.zoom).toInt(), (it.height / look.zoom).toInt())
            }
        }
        if (look.needsShader) picture = replace(picture) { render(it, look) }
        if (look.frameAspect > 0.05f) {
            picture = replace(picture) {
                if (it.width.toFloat() / it.height > look.frameAspect) {
                    cropCenter(it, (it.height * look.frameAspect).toInt(), it.height)
                } else {
                    cropCenter(it, it.width, (it.width / look.frameAspect).toInt())
                }
            }
        }
        return picture
    }

    private inline fun replace(old: Bitmap, make: (Bitmap) -> Bitmap): Bitmap {
        val new = make(old)
        if (new !== old) old.recycle()
        return new
    }

    private fun cropCenter(source: Bitmap, width: Int, height: Int): Bitmap {
        val w = width.coerceIn(1, source.width)
        val h = height.coerceIn(1, source.height)
        return Bitmap.createBitmap(source, (source.width - w) / 2, (source.height - h) / 2, w, h)
    }

    /** Runs the preview's own shader on a still picture, on a temporary offscreen GL context. */
    private fun render(source: Bitmap, look: PhotoLook): Bitmap {
        val faces = if (look.beauty.needsFace) {
            // Searched again, because the face may have moved since the last preview picture.
            runCatching { FaceTracker.findInPhoto(source) }
                .onFailure { android.util.Log.e("LumoraFaces", "No face search in photo", it) }
                .getOrDefault(emptyList())
                .let { FaceFrame.of(it, source.width.toFloat() / source.height) }
        } else {
            FaceFrame.NONE
        }
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)) { "No EGL display." }
        var context = EGL14.EGL_NO_CONTEXT
        var surface = EGL14.EGL_NO_SURFACE
        try {
            val configs = arrayOfNulls<EGLConfig>(1)
            EGL14.eglChooseConfig(
                display,
                intArrayOf(
                    EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
                    EGL14.EGL_RENDERABLE_TYPE, 0x0040, // EGL_OPENGL_ES3_BIT_KHR
                    EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                    EGL14.EGL_NONE,
                ),
                0, configs, 0, 1, IntArray(1), 0,
            )
            context = EGL14.eglCreateContext(
                display, configs[0], EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0,
            )
            surface = EGL14.eglCreatePbufferSurface(
                display, configs[0],
                intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0,
            )
            check(EGL14.eglMakeCurrent(display, surface, surface, context)) { "No EGL context." }
            return draw(source, look, faces)
        } finally {
            EGL14.eglMakeCurrent(
                display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT,
            )
            // Destroying the context frees every texture, buffer and program made in it.
            if (surface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, surface)
            if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
            EGL14.eglTerminate(display)
        }
    }

    private fun draw(source: Bitmap, look: PhotoLook, faces: FaceFrame): Bitmap {
        val limit = IntArray(1)
        GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE, limit, 0)
        check(maxOf(source.width, source.height) <= limit[0]) {
            "Photo is larger than the GPU limit of ${limit[0]}."
        }
        val width = source.width
        val height = source.height
        val textures = IntArray(3)
        GLES30.glGenTextures(3, textures, 0)
        val (input, output, lut) = textures
        for (id in listOf(input, output)) {
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, id)
            for (axis in listOf(GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_TEXTURE_WRAP_T)) {
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, axis, GLES30.GL_CLAMP_TO_EDGE)
            }
            for (filter in listOf(GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_TEXTURE_MAG_FILTER)) {
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, filter, GLES30.GL_LINEAR)
            }
        }
        GLES30.glTexImage2D(
            GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA8, width, height, 0,
            GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, null,
        )
        val framebuffer = IntArray(1)
        GLES30.glGenFramebuffers(1, framebuffer, 0)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffer[0])
        GLES30.glFramebufferTexture2D(
            GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D, output, 0,
        )
        check(
            GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER) ==
                GLES30.GL_FRAMEBUFFER_COMPLETE,
        ) { "Photo framebuffer is incomplete." }

        val program = GlPreviewRenderer.linkProgram(GlPreviewRenderer.PHOTO_FRAGMENT_SHADER)
        GLES30.glUseProgram(program)
        fun at(name: String) = GLES30.glGetUniformLocation(program, name)
        val identity = FloatArray(16).also { android.opengl.Matrix.setIdentityM(it, 0) }
        GLES30.glUniformMatrix4fv(at("uTexMatrix"), 1, false, identity, 0)
        GLES30.glUniformMatrix4fv(at("uFragTexMatrix"), 1, false, identity, 0)
        // The preview shows only the middle of a photo with another shape.
        val aspect = width.toFloat() / height
        val scaleX = maxOf(1f, aspect / look.previewAspect)
        val scaleY = maxOf(1f, look.previewAspect / aspect)
        val portrait = look.previewAspect <= 1f
        val referenceW = if (portrait) REFERENCE_SHORT else REFERENCE_LONG
        val referenceH = if (portrait) REFERENCE_LONG else REFERENCE_SHORT
        GLES30.glUniform2f(at("uScreenScale"), scaleX, scaleY)
        GLES30.glUniform2f(at("uTexelSize"), 1f / (referenceW * scaleX), 1f / (referenceH * scaleY))
        GLES30.glUniform1f(at("uDigitalZoom"), 1f)
        GLES30.glUniform1f(at("uTotalZoom"), 1f)
        val faceTexture = BeautyUniforms.newTexture()
        faces.mask?.let { BeautyUniforms.upload(faceTexture, it) }
        // The bitmap's top row is both the first texture row and the first one read back.
        val beautyUniforms = BeautyUniforms(program)
        GLES30.glUniform1f(at("uPortraitBokeh"), if (look.portraitBlur) 1f else 0f)
        GLES30.glUniform1i(at("uBlurSamples"), BLUR_SAMPLES)
        GLES30.glUniform2f(at("uFocusCenter"), look.focusX, look.focusY)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, input)
        GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, source, 0)
        GLES30.glUniform1i(at("uCameraTex"), 0)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_3D, lut)
        GLES30.glUniform1i(at("uLutTex"), 1)
        GLES30.glUniform1i(at("uFrameTex"), 3)

        val quad = ByteBuffer.allocateDirect(64).order(ByteOrder.nativeOrder()).asFloatBuffer()
        quad.put(floatArrayOf(-1f, -1f, 0f, 0f, 1f, -1f, 1f, 0f, -1f, 1f, 0f, 1f, 1f, 1f, 1f, 1f))
        for (index in 0..1) {
            quad.position(index * 2)
            GLES30.glEnableVertexAttribArray(index)
            GLES30.glVertexAttribPointer(index, 2, GLES30.GL_FLOAT, false, 16, quad)
        }
        var soft: Int? = null
        if (look.beauty.needsLayers) {
            // Smaller copies of the photo keep fine texture from turning into noise.
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, input)
            GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
            GLES30.glTexParameteri(
                GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR,
            )
            val small = SkinLayers.SHORT_EDGE / REFERENCE_SHORT
            val layers = SkinLayers(
                external = false, (referenceW * scaleX * small).toInt(), (referenceH * scaleY * small).toInt(),
            )
            layers.update(0, input, identity, 1f, flipY = false)
            soft = layers.texture
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffer[0])
            GLES30.glUseProgram(program)
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, input)
            GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, 0)
        }
        beautyUniforms.set(look.beauty, faces, aspect, faceTexture, soft, flipY = false)
        GLES30.glViewport(0, 0, width, height)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)

        val pixels = ByteBuffer.allocateDirect(width * height * 4).order(ByteOrder.nativeOrder())
        GLES30.glReadPixels(
            0, 0, width, height, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixels,
        )
        val error = GLES30.glGetError()
        check(error == GLES30.GL_NO_ERROR) { "Photo effects failed with GL error $error." }
        return Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).apply {
            copyPixelsFromBuffer(pixels)
        }
    }
}
