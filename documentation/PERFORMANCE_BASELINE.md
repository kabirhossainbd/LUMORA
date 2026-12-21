# LUMORA — Performance Baseline

**Measurement Status:** **UNMEASURED ON PHYSICAL HARDWARE.**  
Per engineering rules, no fabricated FPS, latency, CPU, or memory numbers are reported here. This document records the current architectural performance characteristics and the exact benchmark suite required in Phase 10.

---

## 1. Observed Execution & Static Baselines

| Check | Result | Notes |
| :--- | :--- | :--- |
| `flutter analyze` | **Passed** (`0` issues) | Verified across `lib/` and `test/` |
| `flutter test` (`test/widget_test.dart`) | **Passed** (`2/2` tests) | Uses `TestDefaultBinaryMessengerBinding` mocks; does not measure native GPU/Camera2 |
| C++17 `lumora_engine` (`ctest`) | **Not run in current audit** | `CMakeLists.txt` and `tests/test_main.cpp` present |
| Android APK / Profile Run | **Not measured** | Requires physical device with `adb` / Android Profiler |
| iOS Metal / AVFoundation Run | **Not measured** | Requires physical iPhone with Xcode Instruments |

---

## 2. Known Performance Bottlenecks in Current Code

1. **Bitmap Decode + Re-encode on Cropped Still Capture (`Camera2Engine.kt:669-684`):**
   - Decoding full JPEG to `Bitmap`, cropping, and compressing at 96% allocates large heap buffers on every zoomed/aspect-cropped shot and strips EXIF.
2. **Darkroom `processPhoto` CPU RGBA8 Round-Trip (`LumoraCameraChannel.kt`):**
   - Full-resolution JPEG decode → `ByteArray` RGBA8 copy → C++ CPU `lumora_process_rgba8` → `Bitmap` → JPEG compress. High memory pressure on 12MP–50MP images if full-res JPEG is enabled.
3. **Histogram & Audio Telemetry Frequency:**
   - `GlPreviewRenderer` samples histogram and `VideoRecorder` computes RMS audio level every ~80ms; must be profiled under 4K/60fps recording to confirm zero frame drops.

---

## 3. Target Benchmark Suite (To Be Measured on Real Devices)

| Metric | Target | Measurement Tool |
| :--- | :--- | :--- |
| Camera Cold Init Time | `< 450 ms` | Android `Camera2` timestamp / iOS `AVCaptureSession` |
| Preview Frame Time | `<= 16.6 ms` (60fps) / `<= 8.3 ms` (120fps UI) | Android GPU Profiling / Xcode Metal System Trace |
| Shutter-to-Capture Latency | `< 150 ms` (JPEG), `< 350 ms` (DNG) | `CaptureCallback.onCaptureStarted` → `onImageAvailable` |
| 1080p60 / 4K30 Dropped Frames | `< 0.5%` over 5-minute run | `MediaCodec` PTS delta & `AVAssetWriter` |
| Peak Memory (Capture + Edit) | `< 350 MB` | Android Studio Profiler / Xcode Instruments |
| Thermal State After 10-Min Video | No ungraceful shutdown; graceful throttle warning | `ThermalMonitor.kt` / `ThermalMonitor.swift` |
