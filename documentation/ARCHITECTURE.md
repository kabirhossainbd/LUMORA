# LUMORA — Architecture & Phase 0 Repository Audit

## 1. Repository Audit Summary

- **Application Shell:** Flutter (`lib/`) with typed, versioned `com.lumora.camera/v1` `MethodChannel` and `com.lumora.camera/v1/telemetry` `EventChannel`.
- **Android Native Camera & GPU:** `android/app/src/main/kotlin/com/example/lumora/camera/` (`Camera2Engine`, `CapabilityProbe`, `GlPreviewRenderer`, `VideoRecorder`, `ThermalMonitor`, `LumoraNativeBridge`) + `android/app/src/main/cpp/` JNI bridge.
- **iOS Native Camera & GPU:** `ios/Runner/Camera/` (`AVFoundationEngine`, `CapabilityProbe`, `MetalPreviewRenderer`, `VideoRecorder`, `ThermalMonitor`, `LumoraEngineBridge.mm`).
- **Shared C++17 Engine:** `engine/` (`color_science`, `cube_lut`, `image_processor`, `lumora_c_api`, `ctest` unit & IQ benchmarks).
- **Commercial Packaging:** `com.lumora.camera` on Android & iOS, ProGuard JNI keep rules, custom opaque launcher icons.

## 2. Architecture Proposal (Phase 1+ Modular UI & Native Parity)

```text
lib/
  core/
    design/       -> Design tokens (colors, typography, spacing, shapes) & ThemeData
    components/   -> Reusable UI library (LumoraButton, LumoraSlider, HistogramView, BeforeAfterSlider, etc.)
    camera/       -> Native bridge contract (v1) + mockable camera controller interface
    storage/      -> Preferences & session media models
  features/
    splash/       -> Screen 01: Splash Screen (animated aperture reveal)
    camera/       -> Screen 02: Main Camera + Screen 04: Video + Screen 05: Mode Selector
    pro_controls/ -> Screen 03: Pro Controls
    settings/     -> Screen 06: Camera Settings
    gallery/      -> Screen 07: Media Gallery
    editor/       -> Screen 08: Photo Editor + Screen 09: Cinematic Filters
    premium/      -> Screen 10: Premium Subscription Screen
```

## 3. Identified Risks & Mitigations

1. **Device Hardware Fragmentation:** Capabilities vary widely across Android OEMs and iPhones. Mitigated by runtime `CapabilityProbe` gating—unsupported controls/modes are never faked.
2. **UI Overflow on Narrow Screens (`<= 332dp`):** Mitigated by compact icon constraints, `FittedBox`/`Wrap`, and responsive layout testing.
3. **Native Plugin Channel Desync on Hot Reload:** Native Kotlin/Swift changes require full reinstall, not hot reload. Mitigated by graceful `MissingPluginException` handling and a clean fallback/mock preview mode in UI development.
