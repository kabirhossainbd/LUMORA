# LUMORA — Technical Risk Register

| ID | Risk | Severity | Impacted Files | Mitigation Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **R-01** | **Still Photos Capped at 1080p & Missing Manual Params** | **Critical** | `Camera2Engine.kt` | Decouple `imageReader` size from preview size; copy ISO/shutter/WB/AF/EV/crop from `previewBuilder` to `captureBuilder`. |
| **R-02** | **iOS Feature Failures (`MissingPluginException`)** | **Critical** | `LumoraCameraChannel.swift`, `AVFoundationEngine.swift` | Implement all 15+ missing MethodChannel handlers and fix `focalLengthsMm` bug in `CapabilityProbe.swift`. |
| **R-03** | **EXIF & Original Quality Loss on Cropped JPEG** | **High** | `Camera2Engine.kt`, `LumoraCameraChannel.kt` | Use `ExifInterface` attribute preservation or crop via lossless/metadata-preserving pipeline; never overwrite originals. |
| **R-04** | **Preview-to-Export Color Mismatch in Editor** | **High** | `media_sheet.dart` | Replace `ColorFilter.matrix` approximation with downscaled C++17 `lumora_process_rgba8` preview. |
| **R-05** | **4K / High-FPS Thermal & Encoder Failure** | **High** | `VideoRecorder.kt`, `Camera2Engine.kt` | Probe real `MediaCodec` / `CamcorderProfile` capabilities before exposing 4K/60fps; enforce thermal throttling hooks. |
| **R-06** | **Assist Overlays (Peaking/Zebra/False Color) Baked Into Video** | **High** | `GlPreviewRenderer.kt` | Ensure `GlPreviewRenderer` renders clean LUT-only frame to `VideoRecorder.inputSurface` and draws assist overlays only to screen preview texture. |
| **R-07** | **No Physical Device Validation Yet** | **Critical** | All native Android/iOS files | Execute device test matrix across low-end, mid-range, and flagship Android + iPhone hardware before commercial release. |
| **R-08** | **Monolithic `main.dart` Regression Risk** | **Medium** | `lib/main.dart` | Incrementally extract camera state controllers and HUD widgets with widget tests covering each extraction. |
| **R-09** | **No Real IAP Validation** | **Medium** | `entitlement_service.dart`, `premium_screen.dart` | Integrate Play Billing & StoreKit 2 with receipt verification before commercial launch. |
