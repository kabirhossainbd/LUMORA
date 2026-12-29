import 'package:flutter/material.dart';

import '../../core/design/lumora_tokens.dart';
import 'beauty_settings.dart';

/// A small face with the part that [tool] works on picked out in color.
class BeautyGlyph extends StatelessWidget {
  const BeautyGlyph(this.tool, {super.key, required this.color, this.accent});

  final BeautyTool tool;
  final Color color;
  final Color? accent;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(34),
    painter: _GlyphPainter(tool, color, accent ?? LumoraColors.rose),
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.tool, this.color, this.accent);

  final BeautyTool tool;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 34);
    Paint line(Color c, [double width = 1.7]) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Paint fill(Color c) => Paint()..color = c;
    final soft = color.withValues(alpha: 0.55);
    Color on(bool active) => active ? accent : soft;

    final face = Path()
      ..moveTo(17, 3)
      ..cubicTo(25, 3, 28, 9, 27.5, 16)
      ..cubicTo(27, 24, 21.5, 31, 17, 31)
      ..cubicTo(12.5, 31, 7, 24, 6.5, 16)
      ..cubicTo(6, 9, 9, 3, 17, 3);
    if (tool == BeautyTool.smooth || tool == BeautyTool.bright) {
      canvas.drawPath(
        face,
        fill(accent.withValues(alpha: tool == BeautyTool.smooth ? 0.5 : 0.22)),
      );
    }
    canvas.drawPath(face, line(color));

    if (tool == BeautyTool.bright) {
      const c = Offset(17, 17);
      canvas.drawCircle(c, 3.6, fill(accent));
      for (var i = 0; i < 8; i++) {
        final d = Offset.fromDirection(i * 0.7853981634);
        canvas.drawLine(c + d * 5.8, c + d * 7.6, line(accent));
      }
      return;
    }

    if (tool == BeautyTool.sharpen || tool == BeautyTool.clarity) {
      // Half the face is crisp, the other half is not.
      canvas.save();
      canvas.clipPath(face);
      if (tool == BeautyTool.clarity) {
        canvas.drawRect(
          const Rect.fromLTRB(17, 0, 34, 34),
          fill(accent.withValues(alpha: 0.75)),
        );
      } else {
        for (var y = 6.0; y < 34; y += 5) {
          canvas.drawLine(Offset(17, y + 4), Offset(30, y - 3), line(accent));
        }
      }
      canvas.restore();
      canvas.drawLine(const Offset(17, 3), const Offset(17, 31), line(color));
      return;
    }

    if (tool == BeautyTool.acne) {
      for (final (x, y) in const [
        (12.0, 19.0),
        (22.5, 18.0),
        (20.5, 21.5),
        (14.0, 6.5),
        (19.0, 7.0),
      ]) {
        canvas.drawCircle(Offset(x, y), 1.3, fill(accent));
      }
    }

    for (final side in const [-1.0, 1.0]) {
      final x = 17 + side * 5.2;
      final big = tool == BeautyTool.eyes;
      final eyeOn = big || tool == BeautyTool.eyeLight;
      final w = big ? 3.8 : 2.8;
      final eye = Path()
        ..moveTo(x - w, 14.5)
        ..quadraticBezierTo(x, 14.5 - w, x + w, 14.5)
        ..quadraticBezierTo(x, 14.5 + w * 0.9, x - w, 14.5);
      if (tool == BeautyTool.shadow) {
        final lid = Path()
          ..moveTo(x - 3.6, 13.4)
          ..quadraticBezierTo(x, 7.2, x + 3.6, 13.4)
          ..quadraticBezierTo(x, 11, x - 3.6, 13.4);
        canvas.drawPath(lid, fill(accent));
      }
      if (tool == BeautyTool.eyeLight) canvas.drawPath(eye, fill(accent));
      canvas.drawPath(eye, line(on(eyeOn), 1.3));
      if (tool == BeautyTool.liner) {
        canvas.drawPath(
          Path()
            ..moveTo(x - side * 3, 14.2)
            ..quadraticBezierTo(x, 11, x + side * 4.4, 12.2),
          line(accent, 2.2),
        );
      }
      if (tool != BeautyTool.shadow) {
        canvas.drawPath(
          Path()
            ..moveTo(x - side * 2.8, 10)
            ..quadraticBezierTo(x + side * 1, 7.8, x + side * 3.4, 9.8),
          line(
            on(tool == BeautyTool.brows),
            tool == BeautyTool.brows ? 2.4 : 1.2,
          ),
        );
      }
      if (tool == BeautyTool.darkCircles) {
        canvas.drawPath(
          Path()
            ..moveTo(x - 3, 16.6)
            ..quadraticBezierTo(x, 20, x + 3, 16.6),
          line(accent, 2),
        );
      }
      if (tool == BeautyTool.wrinkles) {
        canvas.drawPath(
          Path()
            ..moveTo(17 + side * 3, 19)
            ..quadraticBezierTo(17 + side * 6.4, 21, 17 + side * 6, 25.5),
          line(accent, 2),
        );
      }
      if (tool == BeautyTool.contour) {
        canvas.drawPath(
          Path()
            ..moveTo(17 + side * 9, 17.5)
            ..quadraticBezierTo(17 + side * 7, 20, 17 + side * 5, 21),
          line(accent, 2.6),
        );
      }
      if (tool == BeautyTool.blush || tool == BeautyTool.rosy) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(17 + side * 6, 19.5),
            width: 5,
            height: 3.6,
          ),
          fill(accent),
        );
      }
      if (tool == BeautyTool.slim || tool == BeautyTool.jaw) {
        // Arrows that press the sides in.
        final y = tool == BeautyTool.slim ? 18.0 : 25.0;
        final tip = Offset(17 + side * (tool == BeautyTool.slim ? 7.5 : 5), y);
        final paint = line(accent, 2);
        canvas.drawLine(tip, tip + Offset(side * 6.5, 0), paint);
        canvas.drawLine(tip, tip + Offset(side * 2.6, -2.4), paint);
        canvas.drawLine(tip, tip + Offset(side * 2.6, 2.4), paint);
      }
    }

    canvas.drawPath(
      Path()
        ..moveTo(17, 15.5)
        ..lineTo(15.4, 20)
        ..lineTo(18, 20.2),
      line(on(tool == BeautyTool.nose), tool == BeautyTool.nose ? 2.4 : 1.2),
    );

    if (tool == BeautyTool.teeth) {
      final smile = Path()
        ..moveTo(11.6, 22.6)
        ..lineTo(22.4, 22.6)
        ..quadraticBezierTo(17, 31, 11.6, 22.6);
      canvas.drawPath(smile, fill(accent));
      canvas.drawPath(smile, line(color, 1.3));
      return;
    }

    final lipsOn = tool == BeautyTool.lips || tool == BeautyTool.lipstick;
    final lips = Path()
      ..moveTo(12.8, 24.4)
      ..quadraticBezierTo(15.4, 22, 17, 23)
      ..quadraticBezierTo(18.6, 22, 21.2, 24.4)
      ..quadraticBezierTo(17, 28.4, 12.8, 24.4);
    if (tool == BeautyTool.lipstick) canvas.drawPath(lips, fill(accent));
    if (tool != BeautyTool.chin && tool != BeautyTool.jaw) {
      canvas.drawPath(lips, line(on(lipsOn), lipsOn ? 1.8 : 1.2));
    }
    if (tool == BeautyTool.chin) {
      final paint = line(accent, 2);
      canvas.drawLine(const Offset(17, 23.5), const Offset(17, 29.5), paint);
      canvas.drawLine(const Offset(17, 23.5), const Offset(14.6, 26), paint);
      canvas.drawLine(const Offset(17, 23.5), const Offset(19.4, 26), paint);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.tool != tool || old.color != color || old.accent != accent;
}
