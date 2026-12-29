package com.example.lumora

import android.Manifest
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.example.lumora.camera.LumoraCameraChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var cameraChannel: LumoraCameraChannel? = null
    private var pendingPermissionCallback: ((Map<String, Boolean>) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cameraChannel = LumoraCameraChannel(
            context = applicationContext,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            textureRegistry = flutterEngine.renderer,
            permissionRequester = ::requestCameraAndMicPermissions,
        )
    }

    override fun onResume() {
        super.onResume()
        cameraChannel?.setForeground(true)
    }

    override fun onStop() {
        cameraChannel?.setForeground(false)
        super.onStop()
    }

    private fun requestCameraAndMicPermissions(callback: (Map<String, Boolean>) -> Unit) {
        val camGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        val micGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

        if (camGranted && micGranted) {
            callback(mapOf("camera" to true, "microphone" to true))
            return
        }

        pendingPermissionCallback = callback
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST_CODE) {
            val camGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
                PackageManager.PERMISSION_GRANTED
            val micGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
            pendingPermissionCallback?.invoke(
                mapOf("camera" to camGranted, "microphone" to micGranted),
            )
            pendingPermissionCallback = null
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        cameraChannel?.dispose()
        cameraChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val PERMISSION_REQUEST_CODE = 4201
    }
}
