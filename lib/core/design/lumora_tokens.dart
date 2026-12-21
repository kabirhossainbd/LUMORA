import 'package:flutter/material.dart';

/// Official LUMORA Brand Color, Gradient, Spacing, and Typography Tokens.
/// Single source of truth across all screens and components.
class LumoraTokens {
  // Primary Brand Colors
  static const Color obsidianBlack = Color(0xFF080A0F);
  static const Color graphite = Color(0xFF151A24);
  static const Color elevatedSurface = Color(0xFF202633);
  static const Color champagneGold = Color(0xFFD6B779);
  static const Color titaniumSilver = Color(0xFFD8DCE5);
  static const Color electricViolet = Color(0xFF8B6CFF);
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color mutedGrey = Color(0xFF929BAA);

  // Additional Colors
  static const Color deepBlack = Color(0xFF050609);
  static const Color secondarySurface = Color(0xFF10131B);
  static const Color border = Color(0xFF292D38);
  static const Color disabled = Color(0xFF515866);
  static const Color success = Color(0xFF22C55E);
  static const Color error = Color(0xFFFF5252);
  static const Color warning = Color(0xFFF5B942);

  // Soft Tints
  static const Color champagneGoldSoft = Color(0x24D6B779);
  static const Color electricVioletSoft = Color(0x248B6CFF);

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

  // Approved Gradients (Use sparingly)
  static const LinearGradient goldGradient = LinearGradient(
    colors: [Color(0xFFE8D3A1), Color(0xFFD6B779), Color(0xFFA9874E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient violetGradient = LinearGradient(
    colors: [Color(0xFFB39AFF), Color(0xFF8B6CFF), Color(0xFF6343D9)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient darkSurfaceGradient = LinearGradient(
    colors: [Color(0xFF151A24), Color(0xFF080A0F)],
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
