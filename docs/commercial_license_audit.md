# LUMORA Commercial License Audit

All production dependencies in LUMORA use permissive, commercially friendly licenses (zero GPL/AGPL/LGPL copyleft dependencies in shipped binaries).

| Component | Dependency | License | Scope |
| :--- | :--- | :--- | :--- |
| Flutter Framework | `flutter` SDK | BSD-3-Clause | App UI & Platform Channel |
| Cupertino Icons | `cupertino_icons` | MIT | UI Icons |
| Linter | `flutter_lints` | BSD-3-Clause | Dev-only static analysis |
| Shared Engine | C++17 Standard Library (`libc++` / NDK) | Apache-2.0 with LLVM Exception | `engine/` |
| Android Camera & GPU | Android Camera2, MediaCodec, OpenGL ES 3.0 | Android Platform SDK | `android/` |
| Android Unit Tests | `junit:junit:4.13.2` | EPL-1.0 | Test-only (`testImplementation`) |
| iOS Camera & GPU | AVFoundation, Metal, CoreVideo, VideoToolbox | Apple Platform SDK | `ios/` |
