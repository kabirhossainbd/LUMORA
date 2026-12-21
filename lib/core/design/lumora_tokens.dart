import 'package:flutter/material.dart';

/// Official LUMORA Brand Color, Gradient, Spacing, and Typography Tokens.
/// Single source of truth across all screens and components.
class LumoraTokens {
  // Primary Luxury Cinema Palette
  static const Color obsidianBlack = Color(0xFF08090C);
  static const Color secondarySurface = Color(0xFF11151B);
  static const Color graphite = Color(0xFF191F28);
  static const Color elevatedSurface = Color(0xFF202630);
  static const Color champagneGold = Color(0xFFC8A96B);
  static const Color champagneGoldLight = Color(0xFFE8D8B5);
  static const Color warmIvory = Color(0xFFF5F3EE);
  static const Color pureWhite = warmIvory;
  static const Color titaniumSilver = Color(0xFFD5D2CA);
  static const Color mutedGrey = Color(0xFF9299A5);
  static const Color electricViolet = Color(0xFF8B6CFF);

  // Additional Semantic Colors
  static const Color deepBlack = Color(0xFF050608);
  static const Color border = Color(0xFF303944);
  static const Color disabled = Color(0xFF4E5663);
  static const Color success = Color(0xFF22C55E);
  static const Color error = Color(0xFFE5484D);
  static const Color warning = Color(0xFFE5A93B);

  // Soft Tints & Controlled Glass Surfaces
  static const Color champagneGoldSoft = Color(0x24C8A96B);
  static const Color electricVioletSoft = Color(0x248B6CFF);
  static const Color glassDark = Color(0xAD08090C);
  static const Color glassSurface = Color(0xC211151B);
  static const Color glassElevated = Color(0xCC202630);
  static const Color glassBorder = Color(0x24F5F3EE);
  static const Color goldBorder = Color(0x73C8A96B);
  static const Color crimsonBorder = Color(0x80E5484D);

  // Motion Durations & Curves (Unified Timing System)
  static const Duration durationPress = Duration(milliseconds: 120);
  static const Duration durationMicro = Duration(milliseconds: 160);
  static const Duration durationToggle = Duration(milliseconds: 190);
  static const Duration durationTab = Duration(milliseconds: 230);
  static const Duration durationPanel = Duration(milliseconds: 260);
  static const Duration durationSheet = Duration(milliseconds: 320);
  static const Duration durationPage = Duration(milliseconds: 350);

  // Duration aliases
  static const Duration durationFast = durationPress;
  static const Duration durationNormal = durationTab;
  static const Duration durationMedium = durationPanel;
  static const Duration durationSlow = durationPage;

  static const Curve curveStandard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve curveDecelerate = Cubic(0.0, 0.0, 0.2, 1.0);
  static const Curve curveSnappy = Curves.easeOutCubic;

  // Elevation & Subtle Glow
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x52000000),
      blurRadius: 18,
      offset: Offset(0, 8),
    ),
  ];

  static const List<BoxShadow> goldGlow = [
    BoxShadow(
      color: Color(0x33D6B779),
      blurRadius: 16,
      spreadRadius: 1,
    ),
  ];

  // Legacy token aliases for seamless migration
  static const Color background = obsidianBlack;
  static const Color surface = graphite;
  static const Color primaryAccent = champagneGold;
  static const Color primaryAccentSoft = champagneGoldSoft;
  static const Color secondaryAccent = electricViolet;
  static const Color secondaryAccentSoft = electricVioletSoft;
  static const Color primaryText = pureWhite;
  static const Color secondaryText = mutedGrey;
  static const Color divider = border;

  // Semantic Gradients (Refined, Low-Saturation Dark Luxury)
  static const LinearGradient goldGradient = LinearGradient(
    colors: [Color(0xFFE8D8B5), Color(0xFFC8A96B), Color(0xFFA8874B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient selectedControlGradient = LinearGradient(
    colors: [Color(0x2EC8A96B), Color(0x12C8A96B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient recordingGradient = LinearGradient(
    colors: [Color(0x38E5484D), Color(0x18E5484D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient editorHighlightGradient = LinearGradient(
    colors: [Color(0x29C8A96B), Color(0x148B6CFF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient violetGradient = LinearGradient(
    colors: [Color(0xFFB39AFF), Color(0xFF8B6CFF), Color(0xFF6343D9)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkSurfaceGradient = LinearGradient(
    colors: [Color(0xFF191F28), Color(0xFF08090C)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Spacing
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  // Radii
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 16;
  static const double radiusSheet = 24;
  static const double radiusPill = 999;

  // Typography (Manrope)
  static const String fontFamily = 'Manrope';

  static const TextStyle brandLogo = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    color: pureWhite,
    letterSpacing: 6.0,
  );

  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: pureWhite,
    letterSpacing: 0.2,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: pureWhite,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: pureWhite,
  );

  static const TextStyle label = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: titaniumSilver,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    color: mutedGrey,
  );

  static const TextStyle telemetryReadout = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: champagneGold,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle telemetryLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.4,
    color: pureWhite,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle telemetryValue = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.3,
    color: pureWhite,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle telemetryLabel = TextStyle(
    fontFamily: fontFamily,
    fontSize: 9.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    color: mutedGrey,
  );
}

ThemeData buildLumoraDesignTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: LumoraTokens.obsidianBlack,
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(
      fontFamily: LumoraTokens.fontFamily,
      bodyColor: LumoraTokens.pureWhite,
      displayColor: LumoraTokens.pureWhite,
    ),
    primaryTextTheme: base.primaryTextTheme.apply(
      fontFamily: LumoraTokens.fontFamily,
      bodyColor: LumoraTokens.pureWhite,
      displayColor: LumoraTokens.pureWhite,
    ),
    colorScheme: const ColorScheme.dark(
      primary: LumoraTokens.champagneGold,
      onPrimary: LumoraTokens.obsidianBlack,
      secondary: LumoraTokens.electricViolet,
      onSecondary: LumoraTokens.pureWhite,
      surface: LumoraTokens.graphite,
      onSurface: LumoraTokens.pureWhite,
      error: LumoraTokens.error,
    ),
    dividerColor: LumoraTokens.border,
    cardTheme: CardThemeData(
      color: LumoraTokens.graphite,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
        side: const BorderSide(color: LumoraTokens.border),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return LumoraTokens.pureWhite;
        }
        return LumoraTokens.mutedGrey;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return LumoraTokens.champagneGold;
        }
        return LumoraTokens.elevatedSurface;
      }),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: LumoraTokens.champagneGold,
      inactiveTrackColor: LumoraTokens.border,
      thumbColor: LumoraTokens.champagneGold,
      overlayColor: LumoraTokens.champagneGoldSoft,
      trackHeight: 2.5,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
    ),
  );
}
