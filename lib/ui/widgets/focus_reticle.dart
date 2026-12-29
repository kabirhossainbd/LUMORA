import 'package:flutter/material.dart';

import '../../core/design/lumora_tokens.dart';

/// Marks the tapped subject. The sun beside it shows the brightness set by dragging.
class FocusReticle extends StatelessWidget {
  const FocusReticle({
    super.key,
    required this.visible,
    required this.exposure,
    required this.sunOnLeft,
  });

  static const double size = 72;

  /// Distance from the ring's center to the sun.
  static const double sunOffset = 58;

  final bool visible;

  /// Brightness in stops, from -2 to 2.
  final ValueNotifier<double> exposure;
  final bool sunOnLeft;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: LumoraMotion.normal,
    opacity: visible ? 1 : 0,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.45, end: 1),
      duration: LumoraMotion.slow,
      curve: LumoraMotion.enter,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: CustomPaint(
        size: const Size.square(size),
        painter: _ReticlePainter(exposure, sunOnLeft),
      ),
    ),
  );
}

class _ReticlePainter extends CustomPainter {
  _ReticlePainter(this.exposure, this.sunOnLeft) : super(repaint: exposure);

  final ValueNotifier<double> exposure;
  final bool sunOnLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas
      ..drawCircle(center, size.width / 2 - 2, line)
      ..drawCircle(center, 2.5, Paint()..color = Colors.white);

    final x =
        center.dx +
        (sunOnLeft ? -FocusReticle.sunOffset : FocusReticle.sunOffset);
    final sun = Offset(x, center.dy - exposure.value / 2 * 44);
    canvas
      ..drawLine(Offset(x, center.dy - 58), sun.translate(0, -13), line)
      ..drawLine(sun.translate(0, 13), Offset(x, center.dy + 58), line)
      ..drawCircle(sun, 4, Paint()..color = Colors.white);
    canvas.save();
    canvas.translate(sun.dx, sun.dy);
    for (var i = 0; i < 8; i++) {
      canvas
        ..drawLine(const Offset(0, -7), const Offset(0, -9), line)
        ..rotate(3.14159265 / 4);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReticlePainter old) => old.sunOnLeft != sunOnLeft;
}
