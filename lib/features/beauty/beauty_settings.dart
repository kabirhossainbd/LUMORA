import 'package:flutter/painting.dart';

/// The tools of the Beauty panel. The names are also the keys the camera engine reads.
enum BeautyTool {
  smooth('Smooth', BeautyGroup.skin, 0.6),
  acne('Acne', BeautyGroup.skin, 0.7),
  bright('Bright', BeautyGroup.skin, 0.4),
  rosy('Rosy', BeautyGroup.skin, 0.4),
  clarity('Clarity', BeautyGroup.skin, 0.4),
  sharpen('Sharpen', BeautyGroup.skin, 0.4),
  contour('Contour', BeautyGroup.skin, 0.5),
  eyeLight('Bright eye', BeautyGroup.skin, 0.5),
  teeth('Teeth', BeautyGroup.skin, 0.6),
  darkCircles('Dark circle', BeautyGroup.skin, 0.6),
  wrinkles('Wrinkles', BeautyGroup.skin, 0.5),
  slim('Slim', BeautyGroup.shape, 0.4),
  jaw('Jaw', BeautyGroup.shape, 0.4),
  chin('Chin', BeautyGroup.shape, 0.4),
  eyes('Eyes', BeautyGroup.shape, 0.4),
  nose('Nose', BeautyGroup.shape, 0.4),
  lips('Lips', BeautyGroup.shape, 0.4),
  lipstick('Lipstick', BeautyGroup.makeup, 0.7),
  blush('Blush', BeautyGroup.makeup, 0.6),
  shadow('Shadow', BeautyGroup.makeup, 0.6),
  liner('Liner', BeautyGroup.makeup, 0.7),
  brows('Brows', BeautyGroup.makeup, 0.5);

  const BeautyTool(this.label, this.group, this.start);

  final String label;
  final BeautyGroup group;

  /// The strength a tool gets when it is first tapped.
  final double start;

  bool get needsFace => switch (this) {
    smooth || bright || rosy || clarity || sharpen => false,
    _ => true,
  };

  static List<BeautyTool> of(BeautyGroup group) => [
    for (final tool in values)
      if (tool.group == group) tool,
  ];
}

enum BeautyGroup { skin, shape, makeup }

/// Colors to choose from, for the tools that have one.
const beautyColors = <BeautyTool, List<Color>>{
  BeautyTool.lipstick: [
    Color(0xFFC4204A),
    Color(0xFFD9605F),
    Color(0xFFB5534E),
    Color(0xFFA0184F),
    Color(0xFFE2557F),
    Color(0xFF7A1F2E),
    Color(0xFFD96A3C),
  ],
  BeautyTool.blush: [
    Color(0xFFF0787E),
    Color(0xFFF09A78),
    Color(0xFFE86A98),
    Color(0xFFC9655E),
  ],
  BeautyTool.shadow: [
    Color(0xFF9A5A5E),
    Color(0xFFB07A48),
    Color(0xFF8A4A7C),
    Color(0xFF4F5A86),
    Color(0xFF5B4A42),
  ],
};

/// The state of every beauty tool. Strengths run from 0 to 1.
class BeautySettings {
  const BeautySettings({
    this.strengths = const {},
    this.colors = const {},
    this.brightAll = false,
  });

  final Map<BeautyTool, double> strengths;
  final Map<BeautyTool, Color> colors;

  /// Whether Bright works on the whole picture instead of skin only.
  final bool brightAll;

  double operator [](BeautyTool tool) => strengths[tool] ?? 0;

  Color? colorOf(BeautyTool tool) => colors[tool] ?? beautyColors[tool]?.first;

  bool get isOn => strengths.values.any((v) => v > 0);

  bool get needsFace =>
      strengths.entries.any((e) => e.key.needsFace && e.value > 0);

  bool isGroupOn(BeautyGroup group) =>
      strengths.entries.any((e) => e.key.group == group && e.value > 0);

  BeautySettings withStrength(BeautyTool tool, double value) => BeautySettings(
    strengths: {...strengths, tool: value.clamp(0.0, 1.0)},
    colors: colors,
    brightAll: brightAll,
  );

  BeautySettings withColor(BeautyTool tool, Color color) =>
      BeautySettings(strengths: strengths, colors: {...colors, tool: color});

  BeautySettings withBrightAll(bool all) =>
      BeautySettings(strengths: strengths, colors: colors, brightAll: all);

  BeautySettings without(BeautyGroup group) => BeautySettings(
    strengths: {
      for (final e in strengths.entries)
        if (e.key.group != group) e.key: e.value,
    },
    colors: colors,
    brightAll: brightAll,
  );

  Map<String, Object?> toMap() => {
    for (final tool in BeautyTool.values) tool.name: this[tool],
    'brightAll': brightAll,
    'lipColor': colorOf(BeautyTool.lipstick)!.toARGB32(),
    'blushColor': colorOf(BeautyTool.blush)!.toARGB32(),
    'shadowColor': colorOf(BeautyTool.shadow)!.toARGB32(),
  };
}
