# LUMORA — Master Implementation Roadmap

This roadmap sequences work strictly by engineering priority: **Camera Correctness & Parity → Pro Photography & Video → Shared C++17 & GPU Pipeline → UI/UX Polish → Testing & Commercial Release**.

---

## Phase 1: Architecture & Capability Engine
- **Objective:** Refactor monolithic `lib/main.dart` state into clean controllers and complete unified hardware capability detection (including video resolutions, codecs, and physical lenses).
- **Files:** `lib/main.dart`, `lib/camera/camera_contract_v1.dart`, `CapabilityProbe.kt`, `CapabilityProbe.swift` (fix `lensAperture` → real focal lengths).
- **Acceptance Criteria:** Dynamic capability model reports exact photo/video sizes, zoom bounds (`maxZoom` passed to UI instead of hardcoded `50x`), and physical lens list without fabricated values.
- **Complexity:** Medium.

## Phase 2: Camera Session Reliability & Still Capture Fix
- **Objective:** Fix full-resolution still capture, inherit all manual parameters (`ISO`, `Shutter`, `WB`, `Focus`, `EV`, `Flash`, `Zoom`) into `TEMPLATE_STILL_CAPTURE`, preserve EXIF metadata, and harden background/foreground lifecycle & interruption recovery.
- **Files:** `Camera2Engine.kt`, `AVFoundationEngine.swift`.
- **Acceptance Criteria:** Captured JPEGs match full sensor resolution and reflect exact preview exposure/WB/focus/zoom with intact EXIF on physical devices.
- **Complexity:** High.

## Phase 3: iOS Native Channel Parity
- **Objective:** Implement all missing `LumoraCameraClient` methods in `LumoraCameraChannel.swift`, `AVFoundationEngine.swift`, `MetalPreviewRenderer.swift`, and `VideoRecorder.swift` (`setExposureEv`, `setAssists`, `setStabilization`, `setAeLock`, `setPortraitBokeh`, `setFrameAspect`, `setRecordingMuted`, `getAppPrefs`, video player texture).
- **Files:** `ios/Runner/Camera/*.swift`.
- **Acceptance Criteria:** Zero `MissingPluginException` calls on iOS; feature parity across all supported iPhone hardware.
- **Complexity:** High.

## Phase 4: Professional Photography & Computational Modes
- **Objective:** Implement RAW+JPEG dual capture, Burst mode, Exposure Bracketing, multi-frame HDR fusion, genuine multi-frame Night mode (burst + alignment + C++ denoise), and depth/segmentation Portrait bokeh.
- **Files:** `Camera2Engine.kt`, `AVFoundationEngine.swift`, `engine/src/enhance/*`, `lib/main.dart`.
- **Acceptance Criteria:** Night & HDR modes produce verifiable multi-frame output; DNG+JPEG pairs save cleanly.
- **Complexity:** Very High.

## Phase 5: Professional Video & Monitoring
- **Objective:** Add capability-gated **4K (`3840x2160`)**, HEVC/H.265 codec option, pause/resume recording, storage estimation, frame-drop counter, Time-Lapse, and ensure `GlPreviewRenderer` never bakes Focus Peaking/Zebra/False Color overlays into recorded MP4s.
- **Files:** `VideoRecorder.kt`, `GlPreviewRenderer.kt`, `Camera2Engine.kt`, `VideoRecorder.swift`, `lib/main.dart`.
- **Acceptance Criteria:** Validated 1080p/4K MP4s at 24/30/60fps with `<0.5%` dropped frames and verified A/V sync.
- **Complexity:** High.

## Phase 6: Shared C++17 Image Processing, Beauty & Darkroom Editor
- **Objective:** Add tone curves, HSL, vibrance, crop/rotate, DNG decoding (`libraw` / platform RAW decoder), and edge-preserving GPU Beauty engine; replace Flutter `ColorFilter.matrix` editor preview with real downscaled `lumora_process_rgba8` / GPU output.
- **Files:** `engine/src/*`, `engine/include/lumora/*`, `lib/ui/widgets/media_sheet.dart`, `GlPreviewRenderer.kt`, `MetalPreviewRenderer.swift`.
- **Acceptance Criteria:** Darkroom preview matches exported JPEG/PNG; originals are never overwritten; Beauty applies consistently to preview, photo, and video.
- **Complexity:** Very High.

## Phase 7: Persistent Gallery, Custom LUT Import & Settings Completeness
- **Objective:** Index device `MediaStore` / `PHAsset` media, add favorites, sorting/filtering, multi-select batch delete/export, RAW badges, custom `.cube` file import, volume-key shutter, and optional EXIF GPS consent.
- **Files:** `lib/ui/widgets/media_sheet.dart`, `lib/ui/widgets/settings_screen.dart`, `lib/features/filters/filters_screen.dart`, native platform channels.
- **Acceptance Criteria:** Gallery persists across app restarts; all Settings toggles enforce real behavior.
- **Complexity:** Medium.

## Phase 8: Testing, Device Matrix Profiling & Commercial Release
- **Objective:** Run C++ `ctest`, expand unit/integration tests, profile on low/mid/flagship Android + iPhone devices, integrate Google Play Billing / StoreKit 2, and complete store compliance.
- **Files:** `test/*`, `engine/tests/*`, `lib/commercial/entitlement_service.dart`, `docs/*`.
- **Acceptance Criteria:** All automated + physical device matrix tests pass; `PERFORMANCE_BASELINE.md` populated with measured hardware numbers.
- **Complexity:** High.
