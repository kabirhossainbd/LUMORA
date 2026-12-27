package com.example.lumora.camera

import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.util.Range
import android.util.Size

/** Encoder able to handle a given size and rate. [rotated] means it only accepts landscape frames. */
data class EncoderChoice(val name: String, val rotated: Boolean, val bitrateRange: Range<Int>)

data class VideoPlan(
    val size: Size,
    val fps: Int,
    val fpsRange: Range<Int>,
    val mime: String,
    val encoder: EncoderChoice,
)

/** Resolves which size / frame rate / codec combinations the camera and encoder both support. */
object VideoProfiles {
    private val SIZES = listOf(Size(3840, 2160), Size(2560, 1440), Size(1920, 1080), Size(1280, 720))
    private val RATES = listOf(24, 30, 60)
    private val codecs by lazy { MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos }

    fun probe(chars: CameraCharacteristics): List<Map<String, Any>> = SIZES.flatMap { size ->
        RATES.mapNotNull { fps ->
            if (!cameraSupports(chars, size, fps)) return@mapNotNull null
            val avc = findEncoder(MediaFormat.MIMETYPE_VIDEO_AVC, size, fps)
            val hevc = findEncoder(MediaFormat.MIMETYPE_VIDEO_HEVC, size, fps)
            if (avc == null && hevc == null) return@mapNotNull null
            mapOf(
                "width" to size.width,
                "height" to size.height,
                "fps" to fps,
                "avc" to (avc != null),
                "hevc" to (hevc != null),
                "maxBitrate" to listOfNotNull(avc, hevc).minOf { it.bitrateRange.upper },
            )
        }
    }

    /**
     * Returns null when the request cannot be met. Only basic requests (up to 1080p30)
     * fall back to [fallbackSize] or a lower rate, so every camera can record something.
     */
    fun resolve(
        chars: CameraCharacteristics,
        requested: Size,
        fps: Int,
        useHevc: Boolean,
        fallbackSize: Size,
    ): VideoPlan? {
        val mime =
            if (useHevc) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
        if (cameraSupports(chars, requested, fps)) {
            val range = fpsRange(chars, fps)
            val encoder = findEncoder(mime, requested, fps)
            if (range != null && encoder != null) {
                return VideoPlan(requested, fps, range, mime, encoder)
            }
        }
        if (requested.width > 1920 || fps > 30) return null
        val range = fpsRange(chars, fps)
            ?: ranges(chars).filter { it.upper <= 30 }.maxByOrNull { it.upper }
            ?: return null
        val encoder = findEncoder(mime, fallbackSize, range.upper) ?: return null
        return VideoPlan(fallbackSize, range.upper, range, mime, encoder)
    }

    private fun cameraSupports(chars: CameraCharacteristics, size: Size, fps: Int): Boolean {
        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return false
        if (map.getOutputSizes(SurfaceTexture::class.java)?.contains(size) != true) return false
        if (fpsRange(chars, fps) == null) return false
        val minDurationNs = map.getOutputMinFrameDuration(SurfaceTexture::class.java, size)
        return durationAllows(minDurationNs, fps)
    }

    /** A duration of 0 means "not reported", which is only trusted at normal rates. */
    fun durationAllows(minDurationNs: Long, fps: Int): Boolean =
        if (minDurationNs <= 0L) fps <= 30 else 1_000_000_000.0 / minDurationNs >= fps - 0.5

    private fun ranges(chars: CameraCharacteristics): List<Range<Int>> =
        chars.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)?.toList().orEmpty()

    private fun fpsRange(chars: CameraCharacteristics, fps: Int): Range<Int>? {
        val all = ranges(chars)
        return all.getOrNull(pickRange(all.map { it.lower to it.upper }, fps))
    }

    /** Index of the range that tops out at [fps] and dips least below it, or -1. */
    fun pickRange(ranges: List<Pair<Int, Int>>, fps: Int): Int =
        ranges.indices.filter { ranges[it].second == fps }.maxByOrNull { ranges[it].first } ?: -1

    private fun findEncoder(mime: String, size: Size, fps: Int): EncoderChoice? =
        codecs.asSequence()
            .filter { info -> info.isEncoder && info.supportedTypes.any { it.equals(mime, true) } }
            .sortedByDescending(::isHardware)
            // Software encoders cannot keep up with 4K or 60fps in real time.
            .filter { isHardware(it) || (size.width <= 1920 && fps <= 30) }
            .firstNotNullOfOrNull { info ->
                val video = runCatching { info.getCapabilitiesForType(mime).videoCapabilities }
                    .getOrNull() ?: return@firstNotNullOfOrNull null
                when {
                    supports(video, size.height, size.width, fps) ->
                        EncoderChoice(info.name, rotated = false, video.bitrateRange)
                    supports(video, size.width, size.height, fps) ->
                        EncoderChoice(info.name, rotated = true, video.bitrateRange)
                    else -> null
                }
            }

    private fun supports(
        video: MediaCodecInfo.VideoCapabilities,
        width: Int,
        height: Int,
        fps: Int,
    ): Boolean {
        if (video.areSizeAndRateSupported(width, height, fps.toDouble())) return true
        // Some chips declare a codec level below what they guarantee as a performance point.
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            video.supportedWidths.contains(width) &&
            video.supportedHeights.contains(height) &&
            video.supportedPerformancePoints.orEmpty().any {
                it.covers(MediaCodecInfo.VideoCapabilities.PerformancePoint(width, height, fps))
            }
    }

    private fun isHardware(info: MediaCodecInfo): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            info.isHardwareAccelerated
        } else {
            val name = info.name.lowercase()
            !name.startsWith("omx.google.") && !name.startsWith("c2.android.")
        }
}
