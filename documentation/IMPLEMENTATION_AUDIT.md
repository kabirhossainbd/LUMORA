# LUMORA — Implementation Audit

**Audit Type:** Complete Read-Only Source Code Audit  
**Scope:** Flutter (`lib/`, `test/`), Android (`android/`), iOS (`ios/`), Shared C++17 Engine (`engine/`)

---

## 1. Executive Summary

LUMORA has a genuinely native architecture (Flutter UI + Android `Camera2`/`GLES30`/`MediaCodec`/`JNI` + iOS `AVFoundation`/`Metal`/`ObjC++` + C++17 `lumora_engine` + `dart:ffi`), **not** a thin Flutter camera wrapper. However, **only the Flutter analyzer (`flutter analyze`) and mocked MethodChannel widget tests (`flutter test`, 2 tests) have been executed**, and a strict code inspection reveals critical gaps between the UI/marketing surface and the actual hardware/processing implementation—especially on **photo resolution**, **still capture parity with manual controls**, **iOS channel parity**, **4K/codec/time-lapse/panorama**, **DNG RAW development**, and **unverified physical-device behavior**.

---

## 2. Layer-by-Layer Findings

### 2.1 Flutter Layer (`lib/`)
- **What Exists & Works (UI/Contract):**
  - Centralized design tokens (`lib/core/design/lumora_tokens.dart`, `lib/ui/lumora_theme.dart`) and `Manrope` + `Montserrat` fonts.
  - Splash/Onboarding (`lib/features/splash/splash_screen.dart`), Home Dashboard (`lib/features/home/home_dashboard.dart`), Main Camera & Pro Video HUD (`lib/main.dart`), Rotary Pro Wheel (`lib/ui/widgets/pro_wheel.dart`), Zoom Arc (`lib/ui/widgets/zoom_arc_wheel.dart`), Mode Selector (`lib/features/camera/mode_selector_sheet.dart`), Filters (`lib/features/filters/filters_screen.dart`), Media Gallery & Darkroom Editor (`lib/ui/widgets/media_sheet.dart`), Video Player (`lib/ui/widgets/video_player_screen.dart`), Settings (`lib/ui/widgets/settings_screen.dart`), Diagnostics (`lib/ui/widgets/diagnostics_sheet.dart`), Premium (`lib/features/premium/premium_screen.dart`), and `LumoraFfiBridge` (`lib/camera/lumora_ffi_bridge.dart`).
- **Critical Gaps & Issues Found:**
  - **Monolithic `lib/main.dart` (~2,400+ lines):** Camera state, mode orchestration, capture pipelines, viewfinder overlays, and UI widgets are tightly coupled in `_LumoraHomePageState`.
  - **Mock Preview Fallback:** `_mockPreviewActive` exists in `lib/main.dart`; real hardware behavior is only tested via MethodChannel mocks in `test/widget_test.dart`.
  - **Darkroom Editor Preview vs. Export Mismatch:** `_DarkroomGalleryEditorPageState._buildPreviewColorMatrix()` (`lib/ui/widgets/media_sheet.dart`) uses an approximate Flutter `ColorFilter.matrix` for live preview, whereas `_applyAndSave()` invokes native `processPhoto` (C++17 `lumora_process_rgba8`). Preview and exported output are not pixel-identical, and `.dng` files are explicitly skipped (`if (sourcePath.endsWith('.dng')) return;`).
  - **Missing Editor Tools:** Spec requires whites, blacks, vibrance, tint, tone curves, HSL, crop, and rotation; only exposure, contrast, highlights, shadows, denoise, sharpen, and LUT index are implemented.
  - **Missing Gallery Features:** Spec requires favorites, search, multi-select, batch delete/export, and RAW badges; current `LumoraMediaSheet` only supports session list filtering (`All`/`Photos`/`Videos`), single delete, and save-to-gallery.
  - **Simulated/Unimplemented Modes:** `Time Lapse` and `Panorama` are marked `isImplemented = false` in `LumoraCameraMode`. `Night` mode (`lib/main.dart:491`) only sets `setExposureEv(1.0)` + toast (`Night Mode: Low-light + C++17 Denoise`) without multi-frame alignment/fusion. `Portrait` mode applies a GL shader blur (`setPortraitBokeh`) without depth/person segmentation.

### 2.2 Android Native Layer (`android/app/src/main/kotlin/com/example/lumora/`)
- **What Exists:**
  - `CapabilityProbe.kt`: Queries real `CameraCharacteristics` (facing, hardware level, manual sensor/post-processing, RAW, logical multi-camera, ISO, exposure time, min focus distance, focal lengths, FPS ranges, flash, max digital zoom).
  - `Camera2Engine.kt`: Manages `HandlerThread`, `GlPreviewRenderer`, `SurfaceTexture`, `ImageReader`, `DngCreator`, `VideoRecorder`, `setManualControls`, `setZoom`, `setFocusPoint`, `setExposureEv`, `setStabilization`, `setAeLock`.
  - `GlPreviewRenderer.kt`: OpenGL ES 3.0 rendering with LUT, focus peaking, zebras, false color, portrait bokeh, histogram sampling, and recording `Surface` attachment.
  - `VideoRecorder.kt`: Hardware H.264 (`MediaCodec`) + AAC (`AudioRecord` + `MediaMuxer`) with live audio VU metering and `isMuted`.
  - `LumoraCameraChannel.kt` & `LumoraNativeBridge.kt`: Full MethodChannel/EventChannel + JNI bridge.
- **Critical Bugs & Gaps Found:**
  1. **Still Capture Resolution Capped at <= 1920x1080 (`Camera2Engine.kt:123-147`):** `imageReader` is created with `chosenSize` (filtered to `width <= 1920 && height <= 1080`, max ~2MP) instead of the sensor's full JPEG output size (`StreamConfigurationMap.getOutputSizes(ImageFormat.JPEG)`).
  2. **Manual Controls Not Copied to Still Capture (`Camera2Engine.kt:696-702`):** `captureBuilder` (`TEMPLATE_STILL_CAPTURE`) only sets `JPEG_ORIENTATION`. Manual ISO, shutter speed, WB gains, focus distance, EV, flash, and `SCALER_CROP_REGION` (zoom) from `previewBuilder` are **not** applied to still captures.
  3. **EXIF Stripping on Aspect/Zoom Crop (`Camera2Engine.kt:669-684`):** When `activeFrameAspect > 0.05f || activeTotalZoom >= 2.8f`, `capturePhoto` decodes JPEG to `Bitmap` and re-compresses at 96% without copying EXIF metadata.
  4. **Video Resolution Locked to Preview Size (`Camera2Engine.kt:755-757`):** `VideoRecorder` uses `activeWidth x activeHeight` (max 1080p); 4K (`3840x2160`), HEVC/H.265 codec selection, pause/resume, and audio source selection are not implemented.
  5. **Video LUT/Assist Coupling:** Because `GlPreviewRenderer` feeds `VideoRecorder.inputSurface`, LUTs are baked into video, **but** if `PEAK`/`ZEBRA`/`FALSE` overlays are active on the GL shader during recording, verify they are excluded from the recording surface (`GlPreviewRenderer.kt` audit needed at render-pass level).

### 2.3 iOS Native Layer (`ios/Runner/Camera/`)
- **What Exists:**
  - `AVFoundationEngine.swift`, `CapabilityProbe.swift`, `MetalPreviewRenderer.swift`, `VideoRecorder.swift`, `ThermalMonitor.swift`, `LumoraCameraChannel.swift`, `LumoraEngineBridge.mm`.
- **Critical Gaps & Bugs Found:**
  1. **Severe Channel Parity Gap (`LumoraCameraChannel.swift`):** Implements only 15 MethodChannel cases (`getPlatformInfo`, `requestPermissions`, `probeCapabilities`, `startPreview`, `stopPreview`, `setManualControls`, `setLut`, `setFocusPoint`, `setFlashMode`, `setZoom`, `capturePhoto`, `startRecording`, `stopRecording`, `processPhoto`, `saveToGallery`). Missing: `getAppPrefs`, `setOnboardingSeen`, `setExposureEv`, `setFocusPeaking`, `setZebras`, `setFalseColor`, `setAeLock`, `setStabilization`, `setPortraitBokeh`, `setFrameAspect`, `setRecordingMuted`, `openVideoTexture`, `setVideoTexturePlayback`, `seekVideoTexture`, `getVideoTexturePosition`, `closeVideoTexture`, `playVideo`.
  2. **Incorrect Focal Length Metric (`CapabilityProbe.swift:77`):** `"focalLengthsMm": [Double(device.lensAperture)]` reports f-stop aperture as focal length in millimeters.
  3. **Limited Video Config (`AVFoundationEngine.swift:280`):** `startRecording` only accepts `bitrate`; lacks FPS, 4K resolution, and mute control.
  4. **No iOS Build/Device Verification:** Xcode compilation and physical iPhone testing have not been performed in this workspace.

### 2.4 Shared C++17 Engine (`engine/`)
- **What Exists:**
  - `CMakeLists.txt`, `color_science.cpp`, `cube_lut.cpp`, `image_processor.cpp`, `c_api.cpp`, `tests/test_main.cpp`.
  - Clean C ABI (`lumora_engine_version`, `lumora_apply_exposure_ev`, `lumora_parse_cube_lut_rgba`, `lumora_free_lut_buffer`, `lumora_process_rgba8`, `lumora_compute_luma_histogram_rgba8`).
- **Critical Gaps Found:**
  - Missing modules required by specification: `ToneCurve`, `HSL`, `Vibrance`, `LensCorrection`, `ChromaticAberration`, `Perspective`, `ImageAlignment`, `ImageBlending`, `HDRProcessing`, `PanoramaProcessing`, `RawDngDecoder`, and `MediaMetadata` (EXIF).
  - `engine/tests/test_main.cpp` has not been executed in the current session.
