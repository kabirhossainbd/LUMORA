package com.example.lumora.camera

import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.media.MediaCodecList
import android.media.MediaRecorder
import android.os.Build

/**
 * Queries real Camera2 hardware capabilities at runtime without assuming
 * any feature is available on the device.
 */
object CapabilityProbe {

    fun probeAllCameras(context: Context): List<Map<String, Any?>> {
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
            ?: return emptyList()

        return manager.cameraIdList.mapNotNull { cameraId ->
            runCatching {
                val chars = manager.getCameraCharacteristics(cameraId)
                inspectCamera(cameraId, chars)
            }.getOrNull()
        }
    }

    private fun inspectCamera(
        cameraId: String,
        chars: CameraCharacteristics,
    ): Map<String, Any?> {
        val facing = when (chars.get(CameraCharacteristics.LENS_FACING)) {
            CameraCharacteristics.LENS_FACING_BACK -> "back"
            CameraCharacteristics.LENS_FACING_FRONT -> "front"
            CameraCharacteristics.LENS_FACING_EXTERNAL -> "external"
            else -> "unknown"
        }

        val hwLevel = when (chars.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "legacy"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "limited"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "full"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "level_3"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "external"
            else -> "unknown"
        }

        val capabilities = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
            ?: IntArray(0)

        val supportsManualSensor = capabilities.contains(
            CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR,
        )
        val supportsManualPostProcessing = capabilities.contains(
            CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING,
        )
        val supportsRaw = capabilities.contains(
            CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_RAW,
        )
        val supportsLogicalMultiCamera = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            capabilities.contains(
                CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA,
            )
        } else {
            false
        }

        val isoRange = chars.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
        val exposureRangeNs = chars.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
        val minFocusDistance = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE)
        val focalLengths = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
            ?.map { it.toDouble() } ?: emptyList()

        val fpsRanges = chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?.map { listOf(it.lower, it.upper) } ?: emptyList()

        val flashSupported = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        val maxZoom = chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM)
            ?.toDouble() ?: 4.0

        val streamMap = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val maxPhotoSize = streamMap?.getOutputSizes(ImageFormat.JPEG)
            ?.maxByOrNull { it.width * it.height }
            ?.let { listOf(it.width, it.height) }

        val standardVideoTiers = listOf(
            3840 to 2160,
            1920 to 1080,
            1280 to 720,
        )
        val rawVideoSizes = streamMap?.getOutputSizes(MediaRecorder::class.java) ?: emptyArray()
        val supportedVideoSizes = standardVideoTiers
            .filter { (w, h) -> rawVideoSizes.any { it.width == w && it.height == h } }
            .map { (w, h) -> listOf(w, h) }

        val supportsHevc = runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
                info.isEncoder && info.supportedTypes.any { it.equals("video/hevc", ignoreCase = true) }
            }
        }.getOrDefault(false)

        val videoStabModes = chars.get(CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES)
            ?: IntArray(0)
        val oisModes = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION)
            ?: IntArray(0)
        val supportsStabilization = videoStabModes.contains(CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_ON) ||
            oisModes.contains(CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_ON)

        return mapOf(
            "cameraId" to cameraId,
            "facing" to facing,
            "hardwareLevel" to hwLevel,
            "supportsManualSensor" to supportsManualSensor,
            "supportsManualPostProcessing" to supportsManualPostProcessing,
            "supportsRaw" to supportsRaw,
            "supportsLogicalMultiCamera" to supportsLogicalMultiCamera,
            "flashSupported" to flashSupported,
            "isoRange" to isoRange?.let { listOf(it.lower, it.upper) },
            "exposureTimeRangeNs" to exposureRangeNs?.let { listOf(it.lower, it.upper) },
            "minimumFocusDistanceDiopters" to minFocusDistance?.toDouble(),
            "focalLengthsMm" to focalLengths,
            "targetFpsRanges" to fpsRanges,
            "maxZoom" to maxZoom,
            "maxPhotoSize" to maxPhotoSize,
            "supportedVideoSizes" to supportedVideoSizes,
            "supportsHevc" to supportsHevc,
            "supportsStabilization" to supportsStabilization,
        )
    }
}
