import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/design/lumora_tokens.dart';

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

class LumoraFrameGuidePainter extends CustomPainter {
  const LumoraFrameGuidePainter({required this.aspect});

  /// Width / height of the frame.
  final double aspect;

  @override
  void paint(Canvas canvas, Size size) {
    final targetAspect = aspect;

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
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant LumoraFrameGuidePainter oldDelegate) =>
      oldDelegate.aspect != aspect;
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
        ? LumoraColors.rose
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
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(0, size.height - 2),
        Offset(size.width, size.height - 2),
        linePaint,
      );
      return;
    }

    final barW = size.width / bins.length;
    final fillPaint = Paint()..color = Colors.white.withValues(alpha: 0.78);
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
                ? LumoraColors.recording
                : (i >= 4 ? LumoraColors.peach : LumoraColors.success);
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
