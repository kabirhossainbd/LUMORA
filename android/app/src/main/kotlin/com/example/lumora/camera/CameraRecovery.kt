package com.example.lumora.camera

import android.hardware.camera2.CameraManager
import android.os.Handler

/** Decides how long to wait before each reopen attempt, or null once it should give up. */
object RecoveryBackoff {
    private const val FIRST_MS = 300L
    private const val LONGEST_MS = 2_000L
    private const val MAX_ATTEMPTS = 15

    fun delayMs(failedAttempts: Int): Long? =
        if (failedAttempts >= MAX_ATTEMPTS) null
        else minOf(FIRST_MS shl minOf(failedAttempts, 4), LONGEST_MS)
}

/**
 * Schedules reopening of a lost camera. It waits while the app is off screen or another app
 * holds the camera, so two camera apps never fight over it. Returning to the app always
 * triggers a fresh round of attempts.
 */
class CameraRecovery(
    private val manager: CameraManager,
    private val handler: Handler,
    private val reopen: () -> Unit,
) {
    private var cameraId: String? = null
    private var foreground = true
    private var available = false
    private var opening = false
    private var failedAttempts = 0

    private val attempt = Runnable {
        if (cameraId == null || !foreground || opening) return@Runnable
        opening = true
        reopen()
    }

    private val availability = object : CameraManager.AvailabilityCallback() {
        override fun onCameraAvailable(id: String) {
            if (id != cameraId) return
            available = true
            schedule()
        }

        override fun onCameraUnavailable(id: String) {
            if (id == cameraId) available = false
        }
    }

    fun start(id: String) = onHandler {
        if (cameraId == null) manager.registerAvailabilityCallback(availability, handler)
        cameraId = id
        available = false
        opening = false
        failedAttempts = 0
    }

    fun stop() = onHandler {
        handler.removeCallbacks(attempt)
        if (cameraId != null) manager.unregisterAvailabilityCallback(availability)
        cameraId = null
        opening = false
    }

    fun attemptFailed() = onHandler {
        opening = false
        failedAttempts++
        if (available) schedule()
    }

    fun setForeground(visible: Boolean) = onHandler {
        val returned = visible && !foreground
        foreground = visible
        if (returned && cameraId != null) {
            // The app on screen has priority, so try even if another app still holds the camera.
            failedAttempts = 0
            schedule()
        }
    }

    private fun schedule() {
        if (!foreground || opening) return
        val delay = RecoveryBackoff.delayMs(failedAttempts) ?: return
        handler.removeCallbacks(attempt)
        handler.postDelayed(attempt, delay)
    }

    private fun onHandler(block: () -> Unit) {
        if (handler.looper.isCurrentThread) block() else handler.post(block)
    }
}
