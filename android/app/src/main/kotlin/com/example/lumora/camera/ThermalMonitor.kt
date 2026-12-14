package com.example.lumora.camera

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.EventChannel

/**
 * Streams real-time thermal state updates on Android (API 29+ PowerManager)
 * with graceful fallback on older API levels.
 */
class ThermalMonitor(private val context: Context) : EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var thermalListener: Any? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitCurrentStatus()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val listener = PowerManager.OnThermalStatusChangedListener { status ->
                emitStatus(status)
            }
            thermalListener = listener
            pm.addThermalStatusListener(listener)
        }
    }

    override fun onCancel(arguments: Any?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            val listener = thermalListener as? PowerManager.OnThermalStatusChangedListener
            if (pm != null && listener != null) {
                pm.removeThermalStatusListener(listener)
            }
        }
        thermalListener = null
        eventSink = null
    }

    private fun emitCurrentStatus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            emitStatus(pm?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE)
        } else {
            emitPayload("nominal", false)
        }
    }

    private fun emitStatus(status: Int) {
        val (level, throttle) = when (status) {
            PowerManager.THERMAL_STATUS_NONE,
            PowerManager.THERMAL_STATUS_LIGHT -> "nominal" to false
            PowerManager.THERMAL_STATUS_MODERATE -> "fair" to false
            PowerManager.THERMAL_STATUS_SEVERE -> "serious" to true
            PowerManager.THERMAL_STATUS_CRITICAL,
            PowerManager.THERMAL_STATUS_EMERGENCY,
            PowerManager.THERMAL_STATUS_SHUTDOWN -> "critical" to true
            else -> "nominal" to false
        }
        emitPayload(level, throttle)
    }

    private fun emitPayload(level: String, throttle: Boolean) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to level,
                    "isThrottlingRecommended" to throttle,
                ),
            )
        }
    }
}
