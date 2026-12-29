package com.example.lumora.camera

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.EventChannel
import kotlin.math.atan2

/**
 * Streams real-time thermal state updates and horizon roll angle (degrees)
 * for LUMORA's precision level indicator.
 */
class ThermalMonitor(private val context: Context) : EventChannel.StreamHandler, SensorEventListener {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var thermalListener: Any? = null
    private var sensorManager: SensorManager? = null
    private var lastLevel: String = "nominal"
    private var lastThrottle: Boolean = false
    private var smoothedRollDeg: Double = 0.0
    private var lastRollEmitMs: Long = 0L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitCurrentStatus()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null) {
                val listener = PowerManager.OnThermalStatusChangedListener { status ->
                    emitStatus(status)
                }
                thermalListener = listener
                pm.addThermalStatusListener(listener)
            }
        }
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val accel = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        if (sm != null && accel != null) {
            sensorManager = sm
            sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_UI)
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
        sensorManager?.unregisterListener(this)
        sensorManager = null
        thermalListener = null
        eventSink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        val now = System.currentTimeMillis()
        if (now - lastRollEmitMs < 65L) return
        lastRollEmitMs = now

        val ax = event.values[0].toDouble()
        val ay = event.values[1].toDouble()
        val rawDeg = Math.toDegrees(atan2(ax, ay))
        smoothedRollDeg = smoothedRollDeg * 0.72 + rawDeg * 0.28
        emitPayload(lastLevel, lastThrottle, smoothedRollDeg)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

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

    fun emitAudioLevel(audioLevel: Float) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to lastLevel,
                    "isThrottlingRecommended" to lastThrottle,
                    "rollDeg" to smoothedRollDeg,
                    "audioLevel" to audioLevel.toDouble(),
                ),
            )
        }
    }

    /** Reports "lost" or "recovered" when the system takes the camera away or gives it back. */
    fun emitCameraState(state: String) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to lastLevel,
                    "isThrottlingRecommended" to lastThrottle,
                    "rollDeg" to smoothedRollDeg,
                    "cameraState" to state,
                ),
            )
        }
    }

    /** Tells whether the face features have a face to work on. */
    fun emitFaceVisible(visible: Boolean) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to lastLevel,
                    "isThrottlingRecommended" to lastThrottle,
                    "rollDeg" to smoothedRollDeg,
                    "faceVisible" to visible,
                ),
            )
        }
    }

    fun emitHistogram(bins: FloatArray) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to lastLevel,
                    "isThrottlingRecommended" to lastThrottle,
                    "rollDeg" to smoothedRollDeg,
                    "histogram" to bins.map { it.toDouble() },
                ),
            )
        }
    }

    private fun emitPayload(level: String, throttle: Boolean, rollDeg: Double = smoothedRollDeg) {
        lastLevel = level
        lastThrottle = throttle
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "thermal",
                    "level" to level,
                    "isThrottlingRecommended" to throttle,
                    "rollDeg" to rollDeg,
                ),
            )
        }
    }
}
