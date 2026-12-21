# LUMORA — Visual Identity & Motion Audit Report

**Phase:** Phase 1 — Visual Design Audit (Read-Only)  
**Target Direction:** Deep Obsidian (`#08090C`), Graphite (`#11151B`), Dark Slate (`#191F28`), Elevated (`#202630`), Champagne Gold (`#C8A96B` / `#E8D8B5`), Warm Ivory (`#F5F3EE`), Muted Silver (`#9299A5`), Border (`#303944`).

---

## 1. Audited Visual Defects

### 1.1 Color & Contrast Inconsistencies
- **Off-Brand Rainbow Colors in Dashboard (`lib/features/home/home_dashboard.dart:583-607`):** Hardcoded `0xFF60A5FA` (sky blue), `0xFFFBBF24` (amber), `0xFFFACC15` (bright yellow), `0xFF34D399` (emerald) and `0xFFBF5AF2` (`pro_controls_sheet.dart:188`) break the dark luxury Obsidian/Champagne Gold identity.
- **Pure `#000000` / `#FFFFFF` Harsh Contrast:** `zoom_arc_wheel.dart`, `media_sheet.dart`, `video_player_screen.dart`, and `home_dashboard.dart` hardcode `Colors.black.withValues(alpha: ...)` and `Colors.white.withValues(alpha: ...)` instead of Warm Ivory (`#F5F3EE`) and Obsidian (`#08090C`) surface tokens.
- **Cool Grey vs Warm Luxury:** Current `#080A0F` / `#FFFFFF` feels slightly cold/generic compared to `#08090C` Obsidian + `#F5F3EE` Warm Ivory + `#C8A96B` Champagne Gold.

### 1.2 Unrefined Inline Gradients (17+ Inline Instances)
- `home_dashboard.dart` defines **9** separate inline `LinearGradient`s and `splash_screen.dart` defines **8** inline `LinearGradient`s, bypassing `LumoraTokens`.
- Missing semantic gradient tokens for: **Primary Accent**, **Premium CTA**, **Selected Control**, **Subtle Background Depth**, **Recording State**, and **Editor Highlight**.

### 1.3 Iconography Fragmentation (145 Usages, 3 Mixed Styles)
- Audit of `Icons.*` across `lib/`:
  - `*_rounded`: **79** usages
  - `*_outlined`: **44** usages
  - Default sharp Material (`Icons.close`, `Icons.refresh`, `Icons.check`, `Icons.iso`, `Icons.shutter_speed`, `Icons.contrast`, `Icons.memory`, `Icons.nightlight_round`, `Icons.timelapse`): **22** usages
- **Root Fix:** Standardize on **one** cohesive icon style (`Icons.*_rounded` with consistent `LumoraIcons` semantic registry, unified stroke/weight, active/inactive/selected/disabled color & container rules) — zero emojis, zero mixed sharp/outlined/rounded icons.

### 1.4 Component & Layout Deficiencies
- **Home Dashboard (`home_dashboard.dart`):** Card-heavy layout with inconsistent `BoxShadow`s and mixed gradient tiles.
- **Camera Screen (`main.dart`):** Top bar `IconButton`s lack uniform active/pressed/disabled states; telemetry bar only appears when Pro Wheel is open instead of an always-available subtle readout.
- **Pro Controls Sheet (`pro_controls_sheet.dart`) & Diagnostics (`diagnostics_sheet.dart`):** Still use legacy Material icons, `0xFFBF5AF2` hardcoded purple, and older `LumoraColors` aliases.
- **Settings (`settings_screen.dart`) & Premium (`premium_screen.dart`):** Basic Material tiles/switches; Premium screen lacks refined tier comparison & subtle rim-depth surface.

### 1.5 Motion & Rendering Notes
- `BackdropFilter` is **not** used in `lib/` (good for 60/120fps raster performance!).
- Need unified timing tokens matching the exact specification:
  - Press feedback: `100–140ms`
  - Micro animation: `140–180ms`
  - Toggle: `160–220ms`
  - Tab: `200–260ms`
  - Panel: `220–300ms`
  - Bottom sheet: `280–380ms`
  - Page transition: `300–400ms`

---

## 2. Visual QA Environment Status

- **Physical Android Device Detected:** `NLA LX2` (`ABTCBB6119100800`, Android 15 / API 35) via `flutter devices`.
- **Wireless iOS Device Detected:** `iPhone 11 Pro Max` (wireless).
- Live screenshot capture (`adb exec-out screencap -p`) is possible when the Android device is unlocked/authorized during Phase 9 QA.

---

## 3. Phased Execution Plan (Awaiting Approval for Phase 2)

1. **Phase 2:** Upgrade `LumoraTokens` (`#08090C` / `#11151B` / `#191F28` / `#202630` / `#F5F3EE` / `#9299A5` / `#C8A96B` / `#E8D8B5` / `#303944`), semantic gradients, unified `LumoraIcons` registry, spacing scale, and motion timing/curves.
2. **Phase 3:** Refine Camera Screen HUD, top bar alignment, shutter/recording states, and metadata readability.
3. **Phase 4:** Upgrade reusable components (`lumora_components.dart`) with complete Default / Pressed / Active / Selected / Disabled / Loading states.
4. **Phase 5:** Apply new visual system to `home_dashboard.dart` & navigation (remove rainbow colors & inline gradients).
5. **Phase 6:** Refine Gallery, Darkroom & Video Player.
6. **Phase 7:** Refine Settings, Diagnostics, Mode Selector, Filters & Premium.
7. **Phase 8–9:** Performance profiling & Android/iOS visual + functional QA.
