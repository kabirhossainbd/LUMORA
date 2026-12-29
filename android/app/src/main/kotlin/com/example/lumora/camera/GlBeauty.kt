package com.example.lumora.camera

import android.graphics.Color
import android.opengl.GLES11Ext
import android.opengl.GLES30
import android.opengl.GLUtils
import java.nio.ByteBuffer

/** Hands the beauty settings and faces to the shared shader. */
internal class BeautyUniforms(program: Int) {
    private val skin = GLES30.glGetUniformLocation(program, "uSkin")
    private val detail = GLES30.glGetUniformLocation(program, "uDetail")
    private val care = GLES30.glGetUniformLocation(program, "uCare")
    private val softTex = GLES30.glGetUniformLocation(program, "uSoftTex")
    private val layers = GLES30.glGetUniformLocation(program, "uLayers")
    private val shapeA = GLES30.glGetUniformLocation(program, "uShapeA")
    private val shapeB = GLES30.glGetUniformLocation(program, "uShapeB")
    private val lipstick = GLES30.glGetUniformLocation(program, "uLipstick")
    private val blush = GLES30.glGetUniformLocation(program, "uBlush")
    private val shadow = GLES30.glGetUniformLocation(program, "uShadow")
    private val lines = GLES30.glGetUniformLocation(program, "uLines")
    private val faceCount = GLES30.glGetUniformLocation(program, "uFaceCount")
    private val face = GLES30.glGetUniformLocation(program, "uFace")
    private val faceTex = GLES30.glGetUniformLocation(program, "uFaceTex")
    private val makeup = GLES30.glGetUniformLocation(program, "uMakeup")
    private val aspect = GLES30.glGetUniformLocation(program, "uPictureAspect")
    private val flip = GLES30.glGetUniformLocation(program, "uFlipY")

    /** [flipY] is for pictures whose first row is the bottom one. */
    fun set(
        b: BeautySettings, faces: FaceFrame, pictureAspect: Float, faceTexture: Int,
        softTexture: Int?, flipY: Boolean,
    ) {
        GLES30.glUniform4f(skin, b.smooth, b.bright, b.rosy, if (b.brightAll) 1f else 0f)
        GLES30.glUniform3f(detail, b.acne, b.clarity, b.sharpen)
        GLES30.glUniform4f(care, b.contour, b.teeth, b.darkCircles, b.wrinkles)
        GLES30.glUniform1f(layers, if (softTexture != null) 1f else 0f)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE4)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, softTexture ?: 0)
        GLES30.glUniform1i(softTex, 4)
        GLES30.glUniform4f(shapeA, b.slim, b.jaw, b.chin, b.eyes)
        GLES30.glUniform2f(shapeB, b.nose, b.lips)
        color(lipstick, b.lipColor, b.lipstick)
        color(blush, b.blushColor, b.blush)
        color(shadow, b.shadowColor, b.shadow)
        GLES30.glUniform3f(lines, b.liner, b.brows, b.eyeLight)
        GLES30.glUniform1i(faceCount, if (b.needsFace) faces.count else 0)
        GLES30.glUniform4fv(face, FaceFrame.MAX_FACES * FaceFrame.VECTORS, faces.values, 0)
        GLES30.glUniform1f(makeup, if (faces.mask != null) 1f else 0f)
        GLES30.glUniform1f(aspect, pictureAspect)
        GLES30.glUniform1f(flip, if (flipY) 1f else 0f)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE2)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, faceTexture)
        GLES30.glUniform1i(faceTex, 2)
    }

    private fun color(at: Int, color: Int, strength: Float) = GLES30.glUniform4f(
        at, Color.red(color) / 255f, Color.green(color) / 255f, Color.blue(color) / 255f, strength,
    )

    companion object {
        /** A 2D texture that shows a bitmap smoothly. */
        fun newTexture(): Int {
            val id = IntArray(1)
            GLES30.glGenTextures(1, id, 0)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, id[0])
            for (axis in listOf(GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_TEXTURE_WRAP_T)) {
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, axis, GLES30.GL_CLAMP_TO_EDGE)
            }
            for (filter in listOf(GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_TEXTURE_MAG_FILTER)) {
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, filter, GLES30.GL_LINEAR)
            }
            return id[0]
        }

        fun upload(texture: Int, bitmap: android.graphics.Bitmap) {
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture)
            GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, bitmap, 0)
        }
    }
}

/** Makes a small upright copy of the camera picture and finds the faces in it. */
internal class FaceInput(aspect: Float) {
    val width = SHORT_EDGE
    val height = (SHORT_EDGE / aspect).toInt() / 8 * 8
    private val program = GlPreviewRenderer.linkProgram(VERTEX, FRAGMENT)
    private val matrix = GLES30.glGetUniformLocation(program, "uTexMatrix")
    private val zoom = GLES30.glGetUniformLocation(program, "uDigitalZoom")
    private val framebuffer = IntArray(1)
    private val pixels = ByteBuffer.allocateDirect(width * height * 4)

    init {
        val texture = BeautyUniforms.newTexture()
        GLES30.glTexImage2D(
            GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA8, width, height, 0,
            GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, null,
        )
        GLES30.glGenFramebuffers(1, framebuffer, 0)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffer[0])
        GLES30.glFramebufferTexture2D(
            GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D, texture, 0,
        )
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
    }

    /**
     * Where the faces are in this very picture. Waits for the small copy, which is quick, because
     * makeup that belongs to an earlier picture would slip off a moving face.
     */
    fun update(
        follower: FaceFollower, vao: Int, cameraTexture: Int, texMatrix: FloatArray, digitalZoom: Float,
    ): FaceFrame {
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffer[0])
        GLES30.glViewport(0, 0, width, height)
        GLES30.glUseProgram(program)
        GLES30.glUniformMatrix4fv(matrix, 1, false, texMatrix, 0)
        GLES30.glUniform1f(zoom, digitalZoom)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTexture)
        GLES30.glBindVertexArray(vao)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
        GLES30.glBindVertexArray(0)
        pixels.rewind()
        GLES30.glReadPixels(0, 0, width, height, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixels)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        pixels.rewind()
        return follower.update(pixels, width, height)
    }

    private companion object {
        const val SHORT_EDGE = 288

        /** Upside down on purpose: the first row read back is then the top of the picture. */
        const val VERTEX = """#version 300 es
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aTexCoord;
uniform mat4 uTexMatrix;
uniform float uDigitalZoom;
out vec2 vTexCoord;
void main() {
  gl_Position = vec4(aPos.x, -aPos.y, 0.0, 1.0);
  vec2 at = (aTexCoord - 0.5) / max(uDigitalZoom, 1.0) + 0.5;
  vTexCoord = (uTexMatrix * vec4(at, 0.0, 1.0)).xy;
}
"""
        const val FRAGMENT = """#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision mediump float;
uniform samplerExternalOES uCameraTex;
in highp vec2 vTexCoord;
out vec4 fragColor;
void main() { fragColor = vec4(texture(uCameraTex, vTexCoord).rgb, 1.0); }
"""
    }
}
