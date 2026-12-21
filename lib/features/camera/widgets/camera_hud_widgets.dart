import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/lumora_theme.dart';

class LumoraModeTab extends StatelessWidget {
  const LumoraModeTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? LumoraColors.gold.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? LumoraColors.gold.withValues(alpha: 0.55)
                : Colors.transparent,
          ),
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 180),
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? LumoraColors.gold : LumoraColors.textSecondary,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

class LumoraRuleOfThirdsPainter extends CustomPainter {
  const LumoraRuleOfThirdsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 0.8;

    for (var i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class LumoraAssistPill extends StatelessWidget {
  const LumoraAssistPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? LumoraColors.gold
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: active ? LumoraColors.obsidian : LumoraColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class LumoraFrameGuidePainter extends CustomPainter {
  const LumoraFrameGuidePainter({required this.guideIndex});

  final int guideIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final targetAspect = switch (guideIndex) {
      1 => 9.0 / 16.0,
      2 => 1.0 / 2.39,
      3 => 3.0 / 4.0,
      _ => size.width / size.height,
    };

    double guideW = size.width;
    double guideH = guideW / targetAspect;
    if (guideH > size.height) {
      guideH = size.height;
      guideW = guideH * targetAspect;
    }

    final left = (size.width - guideW) / 2;
    final top = (size.height - guideH) / 2;
    final guideRect = Rect.fromLTWH(left, top, guideW, guideH);

    final outerPath = Path()
      ..addRect(Offset.zero & size)
      ..addRect(guideRect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      outerPath,
      Paint()..color = Colors.black.withValues(alpha: 0.52),
    );
    canvas.drawRect(
      guideRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = LumoraColors.gold.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant LumoraFrameGuidePainter oldDelegate) =>
      oldDelegate.guideIndex != guideIndex;
}

class LumoraHorizonLevelPainter extends CustomPainter {
  LumoraHorizonLevelPainter({required this.rollListenable})
      : super(repaint: rollListenable);

  final ValueNotifier<double> rollListenable;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final deg = rollListenable.value;
    final isLevel = deg.abs() < 1.2;
    final color = isLevel
        ? LumoraColors.gold
        : Colors.white.withValues(alpha: 0.75);

    final paint = Paint()
      ..color = color
      ..strokeWidth = isLevel ? 2.0 : 1.4
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx - 52, center.dy),
      Offset(center.dx - 38, center.dy),
      paint,
    );
    canvas.drawLine(
      Offset(center.dx + 38, center.dy),
      Offset(center.dx + 52, center.dy),
      paint,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-deg * math.pi / 180.0);
    canvas.drawLine(const Offset(-32, 0), const Offset(-8, 0), paint);
    canvas.drawLine(const Offset(8, 0), const Offset(32, 0), paint);
    canvas.drawCircle(Offset.zero, 2.2, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant LumoraHorizonLevelPainter oldDelegate) => false;
}

class LumoraLiveHistogramPainter extends CustomPainter {
  LumoraLiveHistogramPainter({required this.binsListenable})
      : super(repaint: binsListenable);

  final ValueNotifier<List<double>> binsListenable;

  @override
  void paint(Canvas canvas, Size size) {
    final bins = binsListenable.value;
    if (bins.isEmpty) {
      final linePaint = Paint()
        ..color = LumoraColors.gold.withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(0, size.height - 2),
        Offset(size.width, size.height - 2),
        linePaint,
      );
      return;
    }

    final barW = size.width / bins.length;
    final fillPaint = Paint()
      ..color = LumoraColors.gold.withValues(alpha: 0.78);
    for (var i = 0; i < bins.length; i++) {
      final h = (bins[i].clamp(0.0, 1.0) * size.height).clamp(1.5, size.height);
      canvas.drawRect(
        Rect.fromLTWH(
          i * barW,
          size.height - h,
          (barW - 0.6).clamp(1.0, barW),
          h,
        ),
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant LumoraLiveHistogramPainter oldDelegate) => false;
}

class LumoraAudioVuMeter extends StatelessWidget {
  const LumoraAudioVuMeter({super.key, required this.levelListenable});

  final ValueNotifier<double> levelListenable;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: levelListenable,
      builder: (context, level, _) {
        const bars = 8;
        final activeBars = (level * bars).round().clamp(0, bars);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(bars, (i) {
            final on = i < activeBars;
            final color = i >= 6
                ? LumoraColors.crimson
                : (i >= 4 ? LumoraColors.gold : LumoraColors.emerald);
            return Container(
              width: 3,
              height: 8,
              margin: const EdgeInsets.only(right: 2),
              decoration: BoxDecoration(
                color: on ? color : Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(1.5),
              ),
            );
          }),
        );
      },
    );
  }
}

class LumoraVideoHudPill extends StatelessWidget {
  const LumoraVideoHudPill({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    this.locked = false,
    this.danger = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool locked;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = danger
        ? LumoraColors.crimson
        : (active ? LumoraColors.gold : LumoraColors.textPrimary);
    final bg = danger
        ? LumoraColors.crimson.withValues(alpha: 0.16)
        : (active
            ? LumoraColors.gold.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.08));
    final border = danger
        ? LumoraColors.crimson.withValues(alpha: 0.5)
        : (active
            ? LumoraColors.gold.withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.12));

    return GestureDetector(
      onTap: locked ? null : onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: locked ? 0.55 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
