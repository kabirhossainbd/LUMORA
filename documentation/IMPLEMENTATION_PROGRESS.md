# LUMORA — Implementation Progress

## Status Overview

- **Phase 0 — Repository Audit:** Completed. `IMPLEMENTATION_AUDIT.md`, `FEATURE_STATUS_MATRIX.md`, `ARCHITECTURE_REVIEW.md`, `PERFORMANCE_BASELINE.md`, `TECHNICAL_RISK_REGISTER.md`, and `MASTER_IMPLEMENTATION_ROADMAP.md` created.
- **Phase 1 — Architecture & Capability Engine:** Completed. Upgraded `CapabilityProbe.kt` & `CapabilityProbe.swift` (`maxPhotoSize`, `supportedVideoSizes`, `supportsHevc`, `supportsStabilization`, fixed iOS `focalLengthsMm`), clamped zoom UI to `cam.maxZoom`, and extracted `lib/features/camera/widgets/camera_hud_widgets.dart`.
- **Phase 2 — Camera Session & Still Capture Fix:** Completed. Decoupled `ImageReader` still size from 1080p preview to full JPEG sensor resolution, inherited manual `ISO`/`Shutter`/`WB`/`Focus`/`EV`/`Flash`/`Zoom` into `TEMPLATE_STILL_CAPTURE`, preserved EXIF metadata on cropped JPEGs, and enabled high-res still capture on iOS.
- **Phase 3 — iOS Native Channel Parity:** Completed. Implemented `getAppPrefs`, `setOnboardingSeen`, `setExposureEv`, `setAssists`, `setStabilization`, `setAeLock`, `setPortraitBokeh`, `setFrameAspect`, `setRecordingMuted`, and `AVPlayer` + `FlutterTexture` video playback in `LumoraCameraChannel.swift`.
- **Phase 4 — Pro Photography:** Completed. Added C++17 `lumora_fuse_burst_rgba8` (Night temporal denoise + HDR EV exposure fusion), Camera2 RAW+JPEG dual capture, `session.captureBurst`, and Flutter `HDR` / `Night` burst integration.
- **Phase 5 — Pro Video:** Completed. Verified GL assist isolation on recording surface (`drawQuad(applyAssists = false)`), added 4K GL viewport, HEVC (`H.265`) encoding, `Pause`/`Resume` recording with monotonic PTS compensation, and capability-gated `1080P/4K` + `H.264/HEVC` + `PAUSE/RESUME` pills in the Pro Video HUD.
- **Phase 6 — Shared C++17 Darkroom Editor & GPU Beauty:** Completed. Replaced approximate `ColorFilter.matrix` preview with debounced C++17 `processPhoto(..., maxEdge: 960)` 1:1 preview, added `Temp K`, `Tint`, and `Rotate 90°`, and implemented edge-preserving skin-aware GPU Beauty (`uBeautyLevel`) in `GlPreviewRenderer.kt` + `BEAUTY` pill in Flutter.
- **Phase 7 — Persistent Gallery:** Completed. Added native `listSessionMedia` & `deleteMediaFile` on Android & iOS, startup media loading in `main.dart`, and `Favorites` filtering in `media_sheet.dart`.

## Verification Status

- `flutter analyze`: `No issues found!`
- `flutter test` (`test/widget_test.dart`): `All tests passed!` (2/2 tests)
- `ctest --test-dir engine/build --output-on-failure`: `1/1 Test #1: lumora_engine_unit_tests ... Passed`
- `./gradlew compileDebugKotlin`: `BUILD SUCCESSFUL`
- `xcrun swiftc -parse ios/Runner/Camera/*.swift`: Passed (`exit code 0`)
- **Remaining:** Physical Android & iOS device matrix profiling (`PERFORMANCE_BASELINE.md`), Play Billing / StoreKit 2 integration, and store release packaging.
