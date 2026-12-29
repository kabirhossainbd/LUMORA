package com.example.lumora.camera

import android.graphics.Rect

/** Finds the part of the camera sensor behind a tap on the preview. */
object FocusMapper {
    /** Half the side of the focus square, as a part of the visible picture's short side. */
    private const val HALF_SIZE = 0.08f

    /**
     * [x] and [y] run from 0 to 1, from the top left of the upright preview. The preview shows
     * the middle of the sensor in the shape of the [streamWidth] x [streamHeight] camera stream.
     *
     * @param visible sensor area the camera uses: all of it, or its crop region on old versions
     * @param sensorOrientation clockwise turn that makes the sensor picture upright
     * @param mirrored true for front cameras, whose preview acts like a mirror
     * @param previewZoom zoom done by the preview itself, unknown to the camera
     */
    fun region(
        x: Float,
        y: Float,
        visible: Rect,
        streamWidth: Int,
        streamHeight: Int,
        sensorOrientation: Int,
        mirrored: Boolean,
        previewZoom: Float,
    ): Rect {
        val zoom = maxOf(1f, previewZoom)
        val px = 0.5f + ((if (mirrored) 1f - x else x).coerceIn(0f, 1f) - 0.5f) / zoom
        val py = 0.5f + (y.coerceIn(0f, 1f) - 0.5f) / zoom
        val (u, v) = when (sensorOrientation) {
            90 -> py to 1f - px
            180 -> 1f - px to 1f - py
            270 -> 1f - py to px
            else -> px to py
        }
        val streamAspect = streamWidth.toFloat() / streamHeight
        val width = minOf(visible.width().toFloat(), visible.height() * streamAspect)
        val height = minOf(visible.height().toFloat(), visible.width() / streamAspect)
        val half = (minOf(width, height) * HALF_SIZE / zoom).coerceAtLeast(32f)
        // Near an edge the square moves inwards instead of shrinking.
        val centerX = (visible.exactCenterX() + (u - 0.5f) * width)
            .coerceIn(visible.left + half, visible.right - half)
        val centerY = (visible.exactCenterY() + (v - 0.5f) * height)
            .coerceIn(visible.top + half, visible.bottom - half)
        return Rect(
            (centerX - half).toInt(),
            (centerY - half).toInt(),
            (centerX + half).toInt(),
            (centerY + half).toInt(),
        )
    }
}
