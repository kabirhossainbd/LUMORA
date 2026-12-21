import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/design/lumora_tokens.dart';

class LumoraColors {
  static const Color obsidian = LumoraTokens.background;
  static const Color surface = LumoraTokens.surface;
  static const Color surfaceElevated = LumoraTokens.elevatedSurface;
  static const Color hairline = LumoraTokens.divider;
  static const Color gold = LumoraTokens.primaryAccent;
  static const Color goldSoft = LumoraTokens.primaryAccentSoft;
  static const Color crimson = LumoraTokens.error;
  static const Color emerald = LumoraTokens.success;
  static const Color accentBlue = LumoraTokens.secondaryAccent;
  static const Color textPrimary = LumoraTokens.primaryText;
  static const Color textSecondary = LumoraTokens.secondaryText;
}

ThemeData buildLumoraTheme() => buildLumoraDesignTheme().copyWith(
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
