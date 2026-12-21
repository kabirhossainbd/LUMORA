# LUMORA — Architecture Review

## 1. Current Architecture Strengths

1. **Genuine Native Camera Core:** Camera hardware access is implemented directly in Android `Camera2` (`Camera2Engine.kt`) and iOS `AVFoundation` (`AVFoundationEngine.swift`) rather than a restrictive high-level plugin.
2. **Zero-Copy Texture Preview:** Both platforms render into Flutter's `TextureRegistry` (`SurfaceTexture` + OpenGL ES 3.0 on Android; `CVPixelBuffer` + Metal on iOS).
3. **Low-Latency FFI Fast Path:** `LumoraFfiBridge` (`lib/camera/lumora_ffi_bridge.dart`) bypasses `MethodChannel` serialization for high-frequency rotary wheel, zoom, and tap-to-focus calls on Android.
4. **Shared C++17 Core:** `engine/` isolates color science (`color_science.cpp`), `.cube` 3D LUT parsing (`cube_lut.cpp`), and image processing (`image_processor.cpp`) behind a clean C ABI (`lumora_c_api.h`).

---

## 2. Architectural Deficiencies Requiring Refactoring

### 2.1 God-Object State in `lib/main.dart`
- `_LumoraHomePageState` exceeds 2,300 lines and mixes navigation stage management, permission handling, camera session lifecycle, capture business logic, Pro Video HUD state, and widget layout.
- **Target Refactor:** Extract dedicated controllers (`CameraSessionController`, `ProControlState`, `VideoRecordingController`, `MediaSessionStore`) and move camera screen UI into `lib/features/camera/camera_screen.dart`.

### 2.2 Asymmetric Android / iOS Native Bridges
- `LumoraCameraChannel.kt` implements ~30 methods, while `LumoraCameraChannel.swift` implements only 15. Any Flutter feature calling `setExposureEv`, `setAssists`, `setStabilization`, `setAeLock`, `setPortraitBokeh`, `setFrameAspect`, `setRecordingMuted`, `getAppPrefs`, or `openVideoTexture` silently no-ops or throws `MissingPluginException` on iOS.
- **Target Refactor:** Establish a strict contract parity checklist for `LumoraCameraClient` so every method is implemented on both `LumoraCameraChannel.kt` and `LumoraCameraChannel.swift`.

### 2.3 Preview Stream vs. Still Capture Pipeline Coupling (`Camera2Engine.kt`)
- `Camera2Engine.kt` couples `imageReader` size to `chosenSize` (`<= 1920x1080`) and builds `TEMPLATE_STILL_CAPTURE` without inheriting manual exposure, ISO, WB, focus, or crop region from `previewBuilder`.
- **Target Refactor:** Separate `previewSize` (display-optimized 1080p) from `stillSize` (full sensor JPEG / RAW capability) and share a `CaptureParameters` helper that applies active manual/AE/AF/AWB/zoom state to both repeating preview and still capture requests.

### 2.4 Editor Preview vs. Export Pipeline Divergence
- `_DarkroomGalleryEditorPageState` uses a Flutter `ColorFilter.matrix` approximation for live editing preview, while export runs C++17 `lumora_process_rgba8`.
- **Target Refactor:** Run a downscaled (e.g., 1080px max edge) RGBA preview buffer directly through `lumora_process_rgba8` via FFI/isolate or GPU shader so preview matches final export 1:1.

### 2.5 Unfinished Computational Photography & RAW Pipeline
- `Night` and `Portrait` modes currently lack multi-frame capture/alignment and depth segmentation.
- RAW `.dng` files can be captured on Android (`DngCreator`), but cannot be decoded or edited in `lumora_engine` or `media_sheet.dart`.
