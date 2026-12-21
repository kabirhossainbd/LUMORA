# LUMORA — UI/UX Audit & Premium Motion Engineering Redesign Plan

**Status:** Phase 1 Complete (Read-Only Audit — No Source Code Modified)  
**Quality Benchmarks:** Blackmagic Camera, Halide Mark II, Adobe Lightroom Mobile

---

## 1. Executive UI/UX & Performance Audit

### 1.1 Design System (`lib/core/design/lumora_tokens.dart`, `lib/ui/lumora_theme.dart`)
- **Strengths:** Clean `ObsidianBlack` (`#080A0F`), `Graphite` (`#151A24`), `ChampagneGold` (`#D6B779`), `ElectricViolet` (`#8B6CFF`), and `Manrope`/`Montserrat` fonts exist.
- **Gaps:**
  - Missing **Motion Tokens** (durations, easing curves, spring parameters).
  - Missing **Blur / Glass / Elevation / Border Tokens** (currently hardcoded `Colors.black54`, `Colors.black87`, `Colors.white.withValues(alpha: 0.14)` across `main.dart` and widgets).
  - Missing **Numeric Camera Telemetry Typography** (`tabularFigures()`, monospace-aligned `ISO`, `1/125s`, `5600K`, `24mm`, `+0.7 EV` styles).
  - Legacy `LumoraColors` bridge (`lumora_theme.dart`) duplicates token names (`accentBlue` mapped to violet) and encourages mixing `LumoraColors` with `LumoraTokens`.

### 1.2 Home Dashboard (`lib/features/home/home_dashboard.dart`, 1,778 lines)
- **Issues:**
  - Overly large single file (`1,778` lines) with repeated card containers and static Material-style `InkWell` tiles.
  - Bottom navigation bar lacks animated active-pill indicator / smooth tab crossfade.
  - Hero carousel & Quick Tools lack staggered entrance choreography and subtle press-scale haptic feedback.
  - Some icons mix `outlined` and `rounded` styles inconsistently.

### 1.3 Main Camera Screen & HUD (`lib/main.dart`, `camera_hud_widgets.dart`)
- **Issues:**
  - **Widget Tree Coupling:** Top bar, viewfinder overlays, assist rail, Pro Video HUD, LUT strip, mode tabs, and bottom deck all live inside `_LumoraHomePageState.build()`. Any `setState()` (e.g., `_recordingSeconds`, `_showFocusReticle`, `_statusBanner`, `_proVideoEnabled`) rebuilds the entire camera scaffold, even though the `Texture` is in a `RepaintBoundary`.
  - **HUD Visual Hierarchy:** Top toolbar uses standard `IconButton`s, while viewfinder has 2 separate horizontal pill strips (`PEAK/ZEBRA/...` at top + Pro Video HUD at bottom) plus zoom pills + LUT strip — creating visual crowding on smaller screens (`360dp`).
  - **Dynamic HUD Visibility:** No clean "Clean Viewfinder / Minimal HUD" toggle to hide secondary pills while framing.
  - **Live Telemetry Strip:** Missing a Blackmagic/Halide-style compact top telemetry readout (`ISO 200 · 1/60s · 5600K · 0.0 EV`) that updates via `ValueNotifier` without rebuilding the scaffold.

### 1.4 Pro Rotary Wheel & Zoom Dial (`pro_wheel.dart`, `zoom_arc_wheel.dart`, `shutter_button.dart`)
- **Strengths:** Both `LumoraProWheel` and `LumoraZoomArcWheel` already use `ValueNotifier`, `RepaintBoundary`, `SpringSimulation` fling physics, and `HapticFeedback.selectionClick()`.
- **Gaps:**
  - `LumoraProWheel` axis tabs (`EV`, `ISO`, `S`, `WB`, `MF`) can be upgraded with an animated sliding pill indicator and sharper tabular numeric readout.
  - `LumoraShutterButton` (`shutter_button.dart`) uses `AnimatedScale` + `AnimatedBuilder` pulse, but inner morph between Photo (white/gold) -> Video (crimson circle) -> Recording (rounded square) can be smoother with `AnimatedContainer` + inner ring progress/border transition.

### 1.5 Gallery & Darkroom Editor (`lib/ui/widgets/media_sheet.dart`, 1,050 lines)
- **Issues:**
  - Uses a basic Material `ChoiceChip` row for LUTs in Darkroom and plain `OutlinedButton` / `FilledButton` (`LumoraColors.accentBlue`!) for Reset/Save instead of Champagne Gold / Graphite pro controls.
  - Missing **Hero transition** from gallery thumbnail to full-screen viewer/Darkroom.
  - Missing **Before / After interactive split-wipe** slider (`BeforeAfterSlider`) — currently only long-press or text toggle.
  - Darkroom sliders use default Material `Slider` styling rather than precision bidirectional center-zero pro sliders (`-2.0 .. 0 .. +2.0`).

### 1.6 LUT Filters, Settings, Premium & Video Player
- **`filters_screen.dart`:** Uses standard Material `ChoiceChip` for categories (`All`, `Cinematic`, `Film`, `Mono`) and `InkWell` cards without color-swatch preview bars or animated selection border.
- **`settings_screen.dart`:** Well-organized cards, but switches/sliders use standard Material styling and `LumoraTokens` vs `LumoraColors` mixed references.
- **`premium_screen.dart`:** Very minimal (`118` lines) — lacks refined pricing/tier selector cards, subtle gold rim lighting, and restore-purchase polish.
- **`video_player_screen.dart`:** Clean symmetrical dock (recently refined), can adopt unified `LumoraGlassPanel` & `LumoraPremiumSlider` tokens.

---

## 2. Target Component & Motion Architecture

### 2.1 Upgraded `LumoraTokens` Design System (`lib/core/design/lumora_tokens.dart`)
Add centralized tokens:
- **Motion Durations:** `durationFast (120ms)`, `durationNormal (220ms)`, `durationMedium (320ms)`, `durationSlow (450ms)`.
- **Motion Curves:** `curveStandard (Cubic(0.2, 0.0, 0.0, 1.0))`, `curveDecelerate (Cubic(0.0, 0.0, 0.2, 1.0))`, `curveSnappy (Curves.easeOutCubic)`.
- **Glass & Border Tokens:** `glassDark (Color(0xA6080A0F))`, `glassSurface (Color(0xB8151A24))`, `glassBorder (Color(0x24FFFFFF))`, `goldBorder (Color(0x73D6B779))`.
- **Numeric Telemetry Typography:** `telemetryLarge`, `telemetryValue`, `telemetryLabel` with `FontFeature.tabularFigures()` and `Manrope` `w600`/`w700`.

### 2.2 Reusable Premium Component Library (`lib/core/components/lumora_components.dart`)
Consolidate and upgrade into:
- `LumoraGlassPanel` (controlled translucent surface with subtle 1px hairline border; avoids heavy `BackdropFilter` over live `Texture` unless explicitly needed)
- `LumoraPremiumButton` (gold gradient / elevated graphite with press-scale `0.97` + haptic + loading state)
- `LumoraHapticControl` (reusable press-scale + haptic wrapper for any interactive control)
- `LumoraPremiumSlider` (precision center-zero or linear pro slider with live numeric pill)
- `LumoraAnimatedTab` / `LumoraSegmentedControl` (animated sliding pill indicator)
- `LumoraAnimatedBottomSheet` (consistent handle, glass/graphite surface, spring entrance)
- `LumoraRecordingIndicator` (isolated `ValueNotifier` timer + pulsing crimson dot + VU meter)
- `LumoraPremiumCard` (subtle surface gradient + 1px border + press state)

---

## 3. Screen-by-Screen Redesign & Performance Plan

1. **Camera HUD (`lib/main.dart` + `camera_hud_widgets.dart`):**
   - Add a **Blackmagic/Halide-style Live Telemetry Bar** (`ISO`, `Shutter`, `WB`, `EV`) driven by `ValueNotifier`s so slider/wheel drags **never rebuild** the camera `Scaffold` or `Texture`.
   - Add **Clean HUD Toggle** (long-press or compact eye/HUD button) to collapse secondary assist pills for unobstructed framing.
   - Replace raw `Colors.black54` / `IconButton`s with `LumoraGlassPanel` + `LumoraHapticControl`.
2. **Home Dashboard (`lib/features/home/home_dashboard.dart`):**
   - Refine hero banner, Quick Tools, Recent Captures strip, and animated bottom navigation pill (`LumoraAnimatedTab`) with staggered entrance and `RepaintBoundary` isolation.
3. **Gallery & Darkroom (`lib/ui/widgets/media_sheet.dart`):**
   - Add `Hero` transitions from grid thumbnails to viewer, interactive **Before/After split comparison** (`BeforeAfterSlider`), custom `LumoraPremiumSlider`s, and Gold `Save` CTA (removing `accentBlue` mismatch).
4. **Filters, Settings & Premium (`filters_screen.dart`, `settings_screen.dart`, `premium_screen.dart`):**
   - Replace raw `ChoiceChip`s with `LumoraAnimatedTab`, add LUT color-palette accent strips on filter cards, and elevate `LumoraPremiumScreen` with sleek tier cards & gold rim accent.

### Performance Guardrails
- **Zero camera session restarts** during any UI/HUD/sheet animation.
- **No `BackdropFilter` stacked on top of live `Texture`** inside high-frequency rebuild paths (use controlled semi-opaque `glassDark` / `glassSurface` + 1px specular border for 60/120fps raster performance).
- **Isolate high-frequency updates** (`_recordingSeconds`, `_zoomNotifier`, `_rollNotifier`, `_histogramNotifier`, `_audioLevelNotifier`) inside leaf `ValueListenableBuilder`s + `RepaintBoundary`.

---

## 4. Phased Implementation Sequence

- **Phase 2:** Upgrade `LumoraTokens` (motion, glass, borders, telemetry typography) + `LumoraTheme`.
- **Phase 3:** Build/upgrade Reusable Component Library (`lumora_components.dart`).
- **Phase 4–5:** Camera HUD Redesign + Motion System (live telemetry strip, clean HUD toggle, `LumoraRecordingIndicator`, `LumoraShutterButton` refinement, zero-rebuild `ValueNotifier` isolation).
- **Phase 6:** Home Dashboard & Navigation Redesign.
- **Phase 7:** Gallery (Hero + grid polish) & Darkroom (Before/After split slider + `LumoraPremiumSlider` + LUT tabs).
- **Phase 8:** Filters, Settings & Premium Redesign.
- **Phase 9–10:** Performance profiling (`flutter analyze`, `flutter test`, `RepaintBoundary` audit) & physical-device validation checklist.
