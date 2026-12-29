package com.example.lumora.camera

import android.opengl.GLES11Ext
import android.opengl.GLES30

/**
 * Splits the picture into layers, so skin can be treated like a retoucher would: tone apart from
 * texture. The result is one small picture whose first row is the top. Its color is the soft tone
 * under the texture; its alpha says how much detail there is, from flat skin (0) to lashes, hair
 * and outlines (1). Its smaller copies (mipmaps) hold the tone of ever wider areas.
 *
 * It is made at a quarter of the preview's size, which keeps it cheap enough for every frame.
 */
internal class SkinLayers(external: Boolean, private val width: Int, private val height: Int) {
    private val shrink = GlPreviewRenderer.linkProgram(VERTEX, if (external) SHRINK_CAMERA else SHRINK)
    private val blur = GlPreviewRenderer.linkProgram(VERTEX, BLUR)
    private val detail = GlPreviewRenderer.linkProgram(VERTEX, DETAIL)
    private val target = if (external) GLES11Ext.GL_TEXTURE_EXTERNAL_OES else GLES30.GL_TEXTURE_2D
    private val textures = IntArray(3)
    private val framebuffers = IntArray(3)

    val texture get() = textures[1]

    init {
        GLES30.glGenFramebuffers(3, framebuffers, 0)
        for (i in 0..2) {
            textures[i] = BeautyUniforms.newTexture()
            GLES30.glTexImage2D(
                GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA8, width, height, 0,
                GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, null,
            )
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffers[i])
            GLES30.glFramebufferTexture2D(
                GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D,
                textures[i], 0,
            )
        }
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
    }

    /** Leaves the screen's framebuffer bound. [flipY] is for sources whose first row is the bottom. */
    fun update(vao: Int, source: Int, texMatrix: FloatArray, zoom: Float, flipY: Boolean) {
        GLES30.glViewport(0, 0, width, height)
        GLES30.glBindVertexArray(vao)
        GLES30.glUseProgram(shrink)
        GLES30.glUniformMatrix4fv(at(shrink, "uTexMatrix"), 1, false, texMatrix, 0)
        GLES30.glUniform1f(at(shrink, "uDigitalZoom"), zoom)
        GLES30.glUniform1f(at(shrink, "uFlip"), if (flipY) -1f else 1f)
        GLES30.glUniform2f(at(shrink, "uStep"), 0.25f / width, 0.25f / height)
        bind(0, target, source)
        draw(0)

        setUp(blur, flat = true)
        pass(from = 0, to = 1, x = 1f, y = 0f, tone = null)
        pass(from = 1, to = 2, x = 0f, y = 1f, tone = null)

        setUp(detail, flat = true)
        GLES30.glUniform1i(at(detail, "uSoft"), 1)
        bind(0, GLES30.GL_TEXTURE_2D, textures[0])
        bind(1, GLES30.GL_TEXTURE_2D, textures[2])
        draw(1)

        setUp(blur, flat = true)
        pass(from = 1, to = 0, x = 1f, y = 0f, tone = null)
        pass(from = 0, to = 1, x = 0f, y = 1f, tone = textures[2])

        GLES30.glBindVertexArray(0)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture)
        GLES30.glTexParameteri(
            GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR,
        )
        GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
    }

    private fun at(program: Int, name: String) = GLES30.glGetUniformLocation(program, name)

    private fun setUp(program: Int, flat: Boolean) {
        GLES30.glUseProgram(program)
        GLES30.glUniformMatrix4fv(at(program, "uTexMatrix"), 1, false, IDENTITY, 0)
        GLES30.glUniform1f(at(program, "uDigitalZoom"), 1f)
        GLES30.glUniform1f(at(program, "uFlip"), if (flat) 1f else -1f)
    }

    private fun pass(from: Int, to: Int, x: Float, y: Float, tone: Int?) {
        GLES30.glUniform2f(at(blur, "uStep"), x / width, y / height)
        GLES30.glUniform1f(at(blur, "uPack"), if (tone != null) 1f else 0f)
        GLES30.glUniform1i(at(blur, "uSoft"), 1)
        bind(0, GLES30.GL_TEXTURE_2D, textures[from])
        bind(1, GLES30.GL_TEXTURE_2D, tone ?: textures[from])
        // While it is drawn from, only the full size of the packed picture is up to date.
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glTexParameteri(
            GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR,
        )
        draw(to)
    }

    private fun bind(unit: Int, kind: Int, id: Int) {
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0 + unit)
        GLES30.glBindTexture(kind, id)
    }

    private fun draw(to: Int) {
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, framebuffers[to])
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
    }

    companion object {
        /** Short edge for a picture framed like the preview. */
        const val SHORT_EDGE = 270

        private val IDENTITY = FloatArray(16).also { android.opengl.Matrix.setIdentityM(it, 0) }

        private const val VERTEX = """#version 300 es
layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aTexCoord;
uniform mat4 uTexMatrix;
uniform float uDigitalZoom;
uniform float uFlip;
uniform vec2 uStep;
out vec2 vAt;
out vec2 vStepX;
out vec2 vStepY;
void main() {
  gl_Position = vec4(aPos.x, aPos.y * uFlip, 0.0, 1.0);
  vec2 at = (aTexCoord - 0.5) / max(uDigitalZoom, 1.0) + 0.5;
  vAt = (uTexMatrix * vec4(at, 0.0, 1.0)).xy;
  vStepX = uTexMatrix[0].xy * uStep.x / max(uDigitalZoom, 1.0);
  vStepY = uTexMatrix[1].xy * uStep.y / max(uDigitalZoom, 1.0);
}
"""
        private const val SHRINK = """#version 300 es
precision highp float;
uniform sampler2D uSource;
in vec2 vAt;
in vec2 vStepX;
in vec2 vStepY;
out vec4 fragColor;
void main() {
  vec3 sum = texture(uSource, vAt - vStepX - vStepY).rgb + texture(uSource, vAt + vStepX - vStepY).rgb
      + texture(uSource, vAt - vStepX + vStepY).rgb + texture(uSource, vAt + vStepX + vStepY).rgb;
  fragColor = vec4(sum * 0.25, 1.0);
}
"""
        private val SHRINK_CAMERA = SHRINK
            .replace("#version 300 es\n", "#version 300 es\n#extension GL_OES_EGL_image_external_essl3 : require\n")
            .replace("sampler2D", "samplerExternalOES")

        // A soft bell curve, about four small pixels wide.
        private const val BLUR = """#version 300 es
precision highp float;
uniform sampler2D uSource;
uniform sampler2D uSoft;
uniform float uPack;
uniform vec2 uStep;
in vec2 vAt;
out vec4 fragColor;
vec3 pair(float d) { return texture(uSource, vAt - uStep * d).rgb + texture(uSource, vAt + uStep * d).rgb; }
void main() {
  vec3 sum = texture(uSource, vAt).rgb * 0.1080 + pair(1.476) * 0.1982 + pair(3.445) * 0.1470
      + pair(5.415) * 0.0757 + pair(7.386) * 0.0251;
  fragColor = uPack > 0.5 ? vec4(texture(uSoft, vAt).rgb, sum.r) : vec4(sum, 1.0);
}
"""
        private const val DETAIL = """#version 300 es
precision highp float;
uniform sampler2D uSource;
uniform sampler2D uSoft;
in vec2 vAt;
out vec4 fragColor;
void main() {
  vec3 d = texture(uSource, vAt).rgb - texture(uSoft, vAt).rgb;
  fragColor = vec4(vec3(min(length(d) * 2.5, 1.0)), 1.0);
}
"""
    }
}
