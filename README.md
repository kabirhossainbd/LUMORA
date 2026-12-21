# LUMORA — Capture. Create. Inspire.

**LUMORA** is a commercial-grade professional camera, video recording, and darkroom photo editing application built with **Flutter**, **native Android (`Camera2` + `OpenGL ES 3.0` + `MediaCodec`/`MediaMuxer`)**, **native iOS (`AVFoundation` + `Metal`)**, and a shared **C++17 image-processing engine (`lumora_engine`)**.

---

## 1. Architecture Overview

LUMORA separates UI, hardware camera control, GPU preview rendering, and image/color science into distinct layers:

1. **Flutter UI & Design System (`lib/`)**
   - Zero-dependency Flutter UI (only `flutter` + `cupertino_icons`) powered by centralized design tokens (`Obsidian Black #080A0F`, `Champagne Gold #D6B779`, `Titanium Silver #D8DCE5`, `Electric Violet #8B6CFF`) and `Manrope` + `Montserrat` typography.
   - Communicates with native camera engines via `LumoraCameraClient` (`MethodChannel` `com.lumora.camera/v1` and `EventChannel` `com.lumora.camera/telemetry`) and direct `dart:ffi` bindings (`LumoraFfiBridge`) for C++17 processing.

2. **Native Android Engine (`android/app/src/main/kotlin/com/example/lumora/camera/`)**
   - `Camera2Engine.kt` & `CapabilityProbe.kt`: Runtime hardware capability probing (ISO range, shutter range, EV compensation, focal lengths, zoom bounds, 60fps support, RAW/DNG, minimum focus distance) and Camera2 capture session management.
   - `GlPreviewRenderer.kt`: OpenGL ES 3.0 shader pipeline rendering live camera frames to Flutter `SurfaceTexture` with real-time 3D `.cube` LUT grading, focus peaking, zebras, false color, portrait bokeh, and frame aspect guides.
   - `VideoRecorder.kt`: Hardware-accelerated H.264 (`MediaCodec`) + AAC (`AudioRecord` + `MediaMuxer`) video recording with monotonic microsecond A/V synchronization, live audio VU telemetry, and live mic mute (`setRecordingMuted`).
   - `ThermalMonitor.kt`: Thermal state monitoring and automatic throttling recommendations.
   - `LumoraNativeBridge.kt`: JNI bridge into the C++17 `lumora_engine`.

3. **Native iOS Engine (`ios/Runner/Camera/`)**
   - `AVFoundationEngine.swift`, `CapabilityProbe.swift`, `MetalPreviewRenderer.swift`, `VideoRecorder.swift`, `ThermalMonitor.swift`, `LumoraEngineBridge.mm`: AVFoundation capture, Metal rendering, and Objective-C++ bridge to `lumora_engine`.

4. **Shared C++17 Image & Color Engine (`engine/`)**
   - `color_science.cpp`: Color space conversions, temperature/tint, exposure, tone mapping.
   - `cube_lut.cpp`: 3D `.cube` LUT parser and trilinear interpolation.
   - `image_processor.cpp`: Non-destructive photo enhancement, denoising, sharpening, highlights/shadows, and contrast/saturation pipeline.
   - `c_api.cpp`: Stable C ABI (`lumora_c_api.h`) consumed by Android JNI, iOS Objective-C++, and Flutter FFI.

---

## 2. Implemented Screens & Features

| Screen / Feature | Location | Key Capabilities |
| :--- | :--- | :--- |
| **Splash & Onboarding** | `lib/features/splash/splash_screen.dart` | Animated `LUMORA` (`Montserrat` ExtraBold + gold gradient `A`) reveal, 3-page swipeable onboarding (`Pro Camera`, `Powerful Editor`, `4K Video`), persisted one-time onboarding state. |
| **Home Dashboard** | `lib/features/home/home_dashboard.dart` | Hero banner, quick-launch cards (`Camera`, `Video`, `Gallery`, `Photo Editor`, `Color Grading`, `Timer`), Quick Tools (`HDR`, `Panorama`, `Night`, `Macro`, `Slow Motion`, `Time Lapse`), local storage/media stats, bottom navigation (`Home`, `Presets`, `Camera`, `Projects`, `More`), and exit confirmation dialog. |
| **Main Camera** | `lib/main.dart` | Full-bleed hardware-aspect-locked live viewfinder, dynamic zoom stops (`1x`–`50x`) + precision `LumoraZoomArcWheel`, tap-to-focus reticle, grid lines, live roll level, live histogram, torch, self-timer (`3s`/`10s`), front/rear switch, and capture modes (`Photo`, `Video`, `Pro`, `Portrait`, `Night`, `Macro`, `Slow-Mo`). |
| **Pro Photo Controls** | `lib/ui/widgets/pro_wheel.dart` | Inline rotary dial (`EV`, `ISO`, `S` Shutter Speed, `WB` Kelvin, `MF` Manual Focus) with `AUTO` reset and live hardware clamping. |
| **Pro Video Recording** | `lib/main.dart`, `VideoRecorder.kt` | Pro Video HUD bar with **FPS selector (`24` / `30` / `60`)**, **Bitrate selector (`16M` / `28M` / `50M`)**, **Live Mic Mute (`MIC` / `MUTE`)** before & during recording, **Stabilization (`STAB`)**, **PRO Manual Wheel** toggle while staying in Video mode, live recording timer, and real-time audio VU meter. |
| **Viewfinder Assist Tools** | `lib/main.dart`, `GlPreviewRenderer.kt` | Live `PEAK` (focus peaking), `ZEBRA` (overexposure stripes), `FALSE` (false color exposure map), `HIST` (live RGB/luma histogram), `LEVEL` (horizon roll indicator), `AE-L` (auto-exposure lock), `STAB`, and frame guides (`FULL`, `16:9`, `2.39:1`, `4:3`). |
| **Cinematic 3D LUT Filters** | `lib/features/filters/filters_screen.dart`, `lib/camera/lut_presets.dart` | Real-time 3D `.cube` LUT presets (`Natural`, `Warm Cinema`, `Teal & Orange`, `Moody`, `Vintage Film`, `Noir`, etc.) with intensity slider and live preview. |
| **Session Media & Gallery** | `lib/ui/widgets/media_sheet.dart` | Animated `All` / `Photos` / `Videos` filter tabs, thumbnail grid with video badges, full-screen photo viewer, save to device Gallery, share/delete, and RAW/DNG support. |
| **Darkroom Photo Editor** | `lib/ui/widgets/media_sheet.dart` | Non-destructive C++17 / native photo editing (`Exposure`, `Contrast`, `Highlights`, `Shadows`, `Saturation`, `Temperature`, `Sharpness`, `Vignette`), Before/After comparison, Undo/Redo, and export. |
| **Video Player** | `lib/ui/widgets/video_player_screen.dart` | Native `MediaPlayer` + `SurfaceTexture` playback, glass Play/Pause, inline scrubber, `-5s` / `+5s` seek, playback speed (`0.5x`–`2.0x`), loop toggle, mute, and Save to Gallery. |
| **Camera Settings** | `lib/ui/widgets/settings_screen.dart` | Video encoding preset (`FPS` & `Bitrate`), RAW/DNG capture toggle, grid lines, hardware compatibility diagnostics (`diagnostics_sheet.dart`), and JSON report export. |
| **Mode Selector & Premium** | `lib/features/camera/mode_selector_sheet.dart`, `lib/features/premium/premium_screen.dart` | Hardware-aware mode grid (`Macro` & `Slow Motion` gated by real device capabilities) and commercial tier/entitlement architecture (`lib/commercial/entitlement_service.dart`). |

---

## 3. Project Structure

```text
LUMORA/
├── lib/
│   ├── main.dart                         # App entry, camera viewfinder, Pro Video HUD, mode & capture orchestration
│   ├── camera/
│   │   ├── camera_contract_v1.dart       # MethodChannel & EventChannel contracts, capability & config models
│   │   ├── lumora_ffi_bridge.dart        # Direct C++17 FFI bindings
│   │   └── lut_presets.dart              # Built-in 3D .cube LUT definitions
│   ├── commercial/
│   │   └── entitlement_service.dart      # Feature entitlements & tier gating
│   ├── core/
│   │   ├── design/lumora_tokens.dart     # Brand colors, spacing, radii, typography tokens
│   │   └── components/lumora_components.dart
│   ├── features/
│   │   ├── splash/splash_screen.dart     # Intro & onboarding flow
│   │   ├── home/home_dashboard.dart      # Dashboard, Quick Tools, Projects/Presets navigation
│   │   ├── camera/mode_selector_sheet.dart
│   │   ├── filters/filters_screen.dart   # Cinematic LUT browser & intensity control
│   │   └── premium/premium_screen.dart
│   └── ui/
│       ├── lumora_theme.dart
│       └── widgets/                      # Pro wheel, zoom arc, shutter button, media gallery, editor, video player, settings, diagnostics
├── android/app/src/main/kotlin/com/example/lumora/
│   ├── MainActivity.kt
│   ├── camera/                           # Camera2Engine, CapabilityProbe, GlPreviewRenderer, VideoRecorder, ThermalMonitor, Channel, JNI Bridge
│   └── design/LumoraThemeTokens.kt
├── ios/Runner/
│   ├── Camera/                           # AVFoundationEngine, CapabilityProbe, MetalPreviewRenderer, VideoRecorder, ThermalMonitor, ObjC++ Bridge
│   └── Design/LumoraDesignTokens.swift
├── engine/                               # Shared C++17 core (color_science, cube_lut, image_processor, c_api, CMakeLists.txt, tests)
├── documentation/                        # ARCHITECTURE.md, DESIGN_SYSTEM.md, FEATURE_GAP_AND_ROADMAP.md, IMPLEMENTATION_PROGRESS.md
└── test/widget_test.dart                 # Flutter widget & contract tests
```

---

## 4. Verification & Development Commands

- **Static analysis:** `flutter analyze`
- **Widget & unit tests:** `flutter test`
- **C++17 engine tests:**
  ```bash
  cmake -S engine -B engine/build && cmake --build engine/build && ctest --test-dir engine/build --output-on-failure
  ```
- **Android build (when targeting a physical device):** `flutter build apk --release` (or `flutter run`)

---

## 5. Additional Documentation

- [Architecture](documentation/ARCHITECTURE.md)
- [Design System](documentation/DESIGN_SYSTEM.md)
- [Feature Gap & Roadmap](documentation/FEATURE_GAP_AND_ROADMAP.md)
- [Implementation Progress](documentation/IMPLEMENTATION_PROGRESS.md)
- [Commercial License Audit](docs/commercial_license_audit.md)
