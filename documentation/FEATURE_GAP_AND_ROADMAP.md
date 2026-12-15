# LUMORA — Feature Gap Analysis & Step-by-Step Implementation Roadmap

This document maps every feature observed in the 15 reference screenshots against LUMORA's current codebase, filtering strictly for features we can implement **100% genuinely** (real Camera2, OpenGL ES 3.0, MediaCodec, C++17, and Flutter hardware/sensor integrations — zero fake UI).

---

## 1. What LUMORA Already Has (100% Implemented)

- **Native Core:** Camera2 + OpenGL ES 3.0 zero-copy preview (`GlPreviewRenderer`), `dart:ffi` direct native control bridge (`lumora_jni.cpp`), C++17 IQ & 3D `.cube` LUT engine, H.264 + AAC `MediaCodec` / `MediaMuxer` video recorder, RAW DNG capture.
- **Pro Assists:** GPU Focus Peaking (`PEAK`), Exposure Zebras (`ZEBRA`), Cinema False Color (`FALSE`), Live GPU Luma Histogram (`HIST`), Accelerometer Horizon Level (`LEVEL`), Hardware `AE-L`, OIS/EIS Stabilization (`STAB`), Frame Aspect Guides (`FULL / 16:9 / 2.39:1 / 4:3`).
- **Modes & Controls:** `Photo`, `Video`, `Pro` (smooth `LumoraProWheel` with `EV`, `ISO`, `Shutter`, `WB`, `Focus`), `Portrait` (GPU Subject Bokeh), `Night` (Low-light + C++17 Denoise), `Macro` (hardware-gated), `Slow Motion` (60fps hardware-gated), Live Audio VU Meter.

---

## 2. Gap Analysis vs. Reference Screenshots

| Reference Feature | Current LUMORA Status | Feasibility |
| :--- | :--- | :--- |
| Curved Arc Focal-Length Zoom Wheel (`35mm–2412mm` / `1x–Max`) | Only `1x / 2x / 3x` pill buttons | **100% Implementable** |
| Zoom PiP Minimap Box (wide frame + crop box when zoomed > 3x) | Missing | **100% Implementable** |
| Short Video (`6s / 15s / 30s / 60s` auto-stop timer) | Only manual start/stop video | **100% Implementable** |
| Pro Video & Portrait Video | Video exists; Pro Wheel & Bokeh can be enabled in Video | **100% Implementable** |
| Real-Time Beauty (`Smooth` & `Whiten` + inline Brightness) | Missing | **100% Implementable (OpenGL ES 3.0)** |
| Camera Control Settings (`Volume Key`, `Touch to Shoot`, `HD Preview`, `Shutter/Focus Sound`, `Burst`, `Restore Defaults`) | Missing | **100% Implementable** |
| Extra Composition Grids (Diagonal / Golden Ratio) | Only 3×3 Rule of Thirds | **100% Implementable** |
| Face Detection Overlay | Missing | **100% Implementable (Camera2 `STATISTICS_FACE_DETECT_MODE`)** |
| Photo Timestamp / Custom Text Watermark + GPS EXIF | Missing | **100% Implementable** |
| Time-Lapse (Speed & Duration) | Disabled in `More` | **100% Implementable (Interval capture -> MP4)** |
| Guided Panorama | Disabled in `More` | **100% Implementable (Gyro pan + strip stitch)** |
| Audio Voice Shutter ("Cheese") | Missing | **Optional (requires speech/energy trigger)** |

---

## 3. Step-by-Step Implementation Plan

### STEP 1 — Curved Arc Zoom Wheel + Telephoto PiP Minimap
- **Goal:** Replace static `1x / 2x / 3x` pills with an interactive, smooth **curved arc focal-length dial** (`24mm / 35mm / 50mm / 85mm / 135mm+` mapped to the device's real `SCALER_AVAILABLE_MAX_DIGITAL_ZOOM` via `dart:ffi`).
- **PiP Minimap:** When `zoom >= 3.0x`, render a compact top-right wide-angle reference box showing the active zoomed crop rectangle (`1 / zoom` scale).
- **Files:** `lib/ui/widgets/zoom_arc_wheel.dart`, `lib/main.dart`, `lib/camera/camera_contract_v1.dart`.

### STEP 2 — Short Video (`6s / 15s / 30s / 60s`), Pro Video & Portrait Video
- **Goal:**
  - **Short Video:** Add `6s`, `15s`, `30s`, `60s` duration selector pills above the mode bar; automatically stops & saves MP4 when the countdown finishes.
  - **Pro Video:** Allow `LumoraProWheel` (`EV / ISO / Shutter / WB / Focus`) while in Video mode.
  - **Portrait Video:** Allow `Portrait` mode to record MP4 with live GPU Subject Bokeh active.
- **Files:** `lib/main.dart`, `lib/features/camera/mode_selector_sheet.dart`.

### STEP 3 — Real-Time Beauty GPU Shader (`Smooth` & `Whiten`)
- **Goal:** Add a `Beauty` mode + compact inline sliders (`Smooth 0–100%`, `Whiten 0–100%`, `Brightness -1..+1`) backed by a fast OpenGL ES 3.0 fragment pass in `GlPreviewRenderer.kt` (edge-preserving skin smoothing + gentle highlight lift) that applies to **both live preview and recorded video/captured photos**.
- **Files:** `android/app/src/main/kotlin/com/example/lumora/camera/GlPreviewRenderer.kt`, `Camera2Engine.kt`, `LumoraCameraChannel.kt`, `lib/main.dart`.

### STEP 4 — Camera Control Settings & Composition Grids
- **Goal:** Add real, persisted (`SharedPreferences` / local JSON) camera controls in `LumoraSettingsScreen`:
  1. **Touch to Shoot** (tap viewfinder to capture photo).
  2. **Volume Key Control** (`KeyEvent.KEYCODE_VOLUME_UP/DOWN` in `MainActivity.kt` triggers shutter).
  3. **HD Preview** (forces screen brightness to max while viewfinder is active, restores on exit).
  4. **Shutter & Focus Sound** (`MediaActionSound` toggle).
  5. **Timed Burst Shoot** (rapid 5-shot burst capture).
  6. **Grid Style Selector** (`Off`, `3×3`, `Diagonal`, `Golden Ratio`).
  7. **Restore Default Settings**.
- **Files:** `android/app/src/main/kotlin/com/example/lumora/MainActivity.kt`, `lib/ui/widgets/settings_screen.dart`, `lib/main.dart`.

### STEP 5 — Face Detection, Photo Timestamp / Custom Watermark & GPS EXIF
- **Goal:**
  - **Face Detection:** Enable Camera2 `STATISTICS_FACE_DETECT_MODE_SIMPLE` when supported and draw live tracking brackets around detected faces.
  - **Photo Stamp & Watermark:** Optional timestamp, date format, and custom text watermark burned cleanly into saved JPEG bottom corner with configurable size & color.
  - **GPS EXIF:** Optional `ExifInterface` lat/lon tag when user grants location permission.
- **Files:** `Camera2Engine.kt`, `LumoraCameraChannel.kt`, `lib/ui/widgets/settings_screen.dart`.

### STEP 6 — Real Time-Lapse & Guided Panorama
- **Goal:**
  - **Time-Lapse:** Configurable speed (`2x`, `5x`, `10x`, `30x`) & duration, feeding frames into `MediaCodec` at time-scaled PTS timestamps to produce smooth MP4 time-lapse videos.
  - **Panorama:** Gyroscope-guided horizontal pan bar with strip-capture & horizontal stitching.
- **Files:** `VideoRecorder.kt`, `Camera2Engine.kt`, `lib/features/camera/mode_selector_sheet.dart`, `lib/main.dart`.
