import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Colors by job. Home, gallery and settings sit on light "paper". The camera, editor and
/// player sit on near-black "ink", so nothing colored distracts from the picture.
abstract final class LumoraColors {
  static const Color rose = Color(0xFFE9315F);
  static const Color peach = Color(0xFFFF9A70);
  static const LinearGradient brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [peach, rose],
  );

  static const Color paper = Color(0xFFFBF7F6);
  static const Color card = Color(0xFFFFFFFF);
  static const Color blush = Color(0xFFFFE8EC);
  static const Color line = Color(0xFFEFE6E6);
  static const Color onPaper = Color(0xFF21181D);
  static const Color onPaperMuted = Color(0xFF7A6D74);

  static const Color ink = Color(0xFF0D0C0F);
  static const Color inkRaised = Color(0xFF1D1B20);
  static const Color inkHigh = Color(0xFF302D34);
  static const Color onInk = Color(0xFFFFFFFF);
  static const Color onInkMuted = Color(0xFFB3ADB8);

  /// Behind controls that float on the live picture.
  static const Color veil = Color(0x66000000);
  static const Color veilStrong = Color(0xD91D1B20);

  static const Color recording = Color(0xFFFF3B30);
  static const Color success = Color(0xFF2FB574);
}

abstract final class LumoraMotion {
  static const Duration quick = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 480);

  static const Curve enter = Cubic(0.16, 1, 0.3, 1);
  static const Curve exit = Cubic(0.4, 0, 1, 1);
  static const Curve spring = Cubic(0.34, 1.45, 0.64, 1);
}

abstract final class LumoraText {
  static const String family = 'Outfit';

  /// Digits of equal width, for values that change.
  static const String numberFamily = 'Manrope';

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w700,
    fontVariations: [FontVariation('wght', 700)],
    letterSpacing: -0.6,
  );
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w700,
    fontVariations: [FontVariation('wght', 700)],
    letterSpacing: -0.3,
  );
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
    fontVariations: [FontVariation('wght', 400)],
  );
  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 1.3,
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation('wght', 600)],
  );
  static const TextStyle small = TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    height: 1.3,
    fontWeight: FontWeight.w500,
    fontVariations: [FontVariation('wght', 500)],
  );

  /// Numbers that change in place without shifting their neighbours.
  static const TextStyle number = TextStyle(
    fontFamily: numberFamily,
    fontSize: 13,
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

ThemeData buildLumoraTheme({Brightness brightness = Brightness.light}) {
  final dark = brightness == Brightness.dark;
  final ground = dark ? LumoraColors.ink : LumoraColors.paper;
  final raised = dark ? LumoraColors.inkRaised : LumoraColors.card;
  final on = dark ? LumoraColors.onInk : LumoraColors.onPaper;
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: ground,
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(
      fontFamily: LumoraText.family,
      bodyColor: on,
      displayColor: on,
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: LumoraColors.rose,
      brightness: brightness,
    ).copyWith(primary: LumoraColors.rose, surface: raised, onSurface: on),
    appBarTheme: AppBarTheme(
      backgroundColor: ground,
      foregroundColor: on,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: LumoraText.title.copyWith(color: on),
    ),
    dividerTheme: DividerThemeData(
      color: dark ? LumoraColors.inkHigh : LumoraColors.line,
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: raised,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: LumoraText.title.copyWith(color: on),
      contentTextStyle: LumoraText.body.copyWith(
        color: dark ? LumoraColors.onInkMuted : LumoraColors.onPaperMuted,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
