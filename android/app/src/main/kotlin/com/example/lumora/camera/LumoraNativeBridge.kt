package com.example.lumora.camera

object LumoraNativeBridge {
    init {
        System.loadLibrary("lumora_jni")
    }

    external fun nativeEngineVersion(): String

    external fun nativeRegisterEngine(engine: Camera2Engine)

    external fun nativeUnregisterEngine()

    /**
     * Parses a .cube 3D LUT via the shared C++17 engine.
     * Returns [lutSize, r0, g0, b0, a0, ...] or null if invalid.
     */
    external fun nativeParseCubeLutRgba(cubeText: String): FloatArray?

    /**
     * Processes an RGBA8 buffer through the shared C++17 IQ pipeline.
     * params = [exposureEv, contrast, highlights, shadows, wbKelvin, wbTint,
     *           skinProtect, denoiseStrength, sharpenAmount, lutIntensity]
     */
    external fun nativeProcessRgba8(
        srcRgba: ByteArray,
        dstRgba: ByteArray,
        width: Int,
        height: Int,
        params: FloatArray,
        cubeText: String?,
    ): Boolean

    /**
     * Computes linear RGB white balance gains [r, g, b] from Kelvin and tint
     * using the shared C++17 color science engine.
     */
    external fun nativeComputeWbGains(kelvin: Float, tint: Float): FloatArray

    /**
     * Computes a normalized [0..1] luma histogram from an RGBA8 buffer.
     */
    external fun nativeComputeLumaHistogram(
        rgba: ByteArray,
        width: Int,
        height: Int,
        numBins: Int,
    ): FloatArray?

    /**
     * Fuses multiple RGBA8 burst frames via the shared C++17 engine
     * (temporal Night denoise when hdrMode=false, exposure fusion when hdrMode=true).
     */
    external fun nativeFuseBurstRgba8(
        frames: Array<ByteArray>,
        dstRgba: ByteArray,
        width: Int,
        height: Int,
        hdrMode: Boolean,
    ): Boolean
}
