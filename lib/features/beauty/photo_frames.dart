import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// Decorations laid over the picture. They are drawn for the shape of the picture, so borders
/// are never stretched, and the same drawing goes into photos and videos.
enum PhotoFrame {
  none('None'),
  white('White'),
  instant('Instant'),
  film('Film'),
  arch('Arch'),
  gold('Gold'),
  sunset('Sunset'),
  hearts('Hearts'),
  stars('Stars');

  const PhotoFrame(this.label);

  final String label;

  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 100;
    final all = Offset.zero & size;
    Path around(RRect hole) => Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(all)
      ..addRRect(hole);
    RRect inset(double side, {double? bottom, double radius = 0}) =>
        RRect.fromLTRBR(
          side * unit,
          side * unit,
          size.width - side * unit,
          size.height - (bottom ?? side) * unit,
          Radius.circular(radius * unit),
        );
    switch (this) {
      case none:
        break;
      case white:
        canvas.drawPath(
          around(inset(5, radius: 3)),
          Paint()..color = const Color(0xFFFFFFFF),
        );
      case instant:
        final hole = inset(6, bottom: 24, radius: 0.6);
        canvas.drawPath(around(hole), Paint()..color = const Color(0xFFFAF7F2));
        // The picture sits a little below the paper.
        canvas.drawRRect(
          hole,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5 * unit
            ..color = const Color(0x40000000),
        );
      case film:
        final black = Paint()..color = const Color(0xFF111013);
        final band = 11 * unit;
        canvas.drawRect(Rect.fromLTWH(0, 0, band, size.height), black);
        canvas.drawRect(
          Rect.fromLTWH(size.width - band, 0, band, size.height),
          black,
        );
        final hole = Paint()..color = const Color(0xFFEFE9E2);
        final count = (size.height / (10 * unit)).round();
        final step = size.height / count;
        for (var i = 0; i < count; i++) {
          for (final x in [band / 2, size.width - band / 2]) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: Offset(x, step * (i + 0.5)),
                  width: 5 * unit,
                  height: 6 * unit,
                ),
                Radius.circular(1.2 * unit),
              ),
              hole,
            );
          }
        }
      case arch:
        final width = size.width - 14 * unit;
        final hole = RRect.fromRectAndCorners(
          Rect.fromLTRB(
            7 * unit,
            8 * unit,
            size.width - 7 * unit,
            size.height - 8 * unit,
          ),
          topLeft: Radius.circular(width / 2),
          topRight: Radius.circular(width / 2),
          bottomLeft: Radius.circular(3 * unit),
          bottomRight: Radius.circular(3 * unit),
        );
        canvas.drawPath(around(hole), Paint()..color = const Color(0xFFF6E3DC));
        canvas.drawRRect(
          hole.inflate(2 * unit),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5 * unit
            ..color = const Color(0xFFC98B7B),
        );
      case gold:
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..shader = ui.Gradient.linear(
            Offset.zero,
            size.bottomRight(Offset.zero),
            const [
              Color(0xFFF6E0A4),
              Color(0xFFC79A4A),
              Color(0xFFF9EBC0),
              Color(0xFFB98638),
            ],
            const [0, 0.35, 0.6, 1],
          );
        canvas.drawRRect(inset(4), paint..strokeWidth = 0.9 * unit);
        canvas.drawRRect(inset(6), paint..strokeWidth = 0.35 * unit);
      case sunset:
        canvas.drawPath(
          around(inset(5, radius: 8)),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              size.bottomRight(Offset.zero),
              const [Color(0xFFFFB08A), Color(0xFFE9315F), Color(0xFF7C3FA8)],
              const [0, 0.55, 1],
            ),
        );
      case hearts:
        _scatter(size, unit, seed: 7, (at, r, turn, i) {
          canvas.save();
          canvas.translate(at.dx, at.dy);
          canvas.rotate(turn * 0.5);
          canvas.drawPath(
            _heart(r),
            Paint()
              ..color = const [
                Color(0xFFFF5D86),
                Color(0xFFFFA6BC),
                Color(0xFFE9315F),
                Color(0xFFFFFFFF),
              ][i % 4],
          );
          canvas.restore();
        });
      case stars:
        _scatter(size, unit, seed: 21, (at, r, turn, i) {
          final glow = Paint()
            ..color = const Color(0x66FFF3C4)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.5);
          final star = _sparkle(at, r * 1.15);
          canvas.drawPath(star, glow);
          canvas.drawPath(
            star,
            Paint()
              ..color = i.isEven
                  ? const Color(0xFFFFFFFF)
                  : const Color(0xFFFFE08A),
          );
        });
    }
  }

  /// Shapes along the edges, thicker in two corners, never over the middle.
  static void _scatter(
    Size size,
    double unit,
    void Function(Offset at, double radius, double turn, int index) draw, {
    required int seed,
  }) {
    final random = math.Random(seed);
    final placed = <(Offset, double)>[];
    var tries = 0;
    while (placed.length < 46 && tries++ < 1500) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final edge = [
        at.dx,
        at.dy,
        size.width - at.dx,
        size.height - at.dy,
      ].reduce(math.min);
      final corner = math.min(
        at.distance,
        (at - size.bottomRight(Offset.zero)).distance,
      );
      final reach = corner < 45 * unit ? 17 * unit : 8 * unit;
      if (edge > reach) continue;
      final r = (1.6 + random.nextDouble() * 3.4) * unit;
      if (placed.any((p) => (p.$1 - at).distance < p.$2 + r + unit)) continue;
      placed.add((at, r));
      draw(at, r, random.nextDouble() * 2 - 1, placed.length);
    }
  }

  static Path _heart(double r) => Path()
    ..moveTo(0, r * 0.95)
    ..cubicTo(-r * 1.6, -r * 0.1, -r * 0.8, -r * 1.25, 0, -r * 0.4)
    ..cubicTo(r * 0.8, -r * 1.25, r * 1.6, -r * 0.1, 0, r * 0.95)
    ..close();

  static Path _sparkle(Offset c, double r) {
    final path = Path()..moveTo(c.dx, c.dy - r);
    for (var i = 1; i <= 4; i++) {
      final end = -math.pi / 2 + i * math.pi / 2;
      final middle = end - math.pi / 4;
      path.quadraticBezierTo(
        c.dx + math.cos(middle) * r * 0.16,
        c.dy + math.sin(middle) * r * 0.16,
        c.dx + math.cos(end) * r,
        c.dy + math.sin(end) * r,
      );
    }
    return path..close();
  }

  /// The frame as a see-through PNG for a picture of [aspect] (width / height).
  Future<Uint8List?> toPng(double aspect) async {
    if (this == none) return null;
    const short = 1080.0;
    final size = aspect <= 1
        ? Size(short, (short / aspect).roundToDouble())
        : Size((short * aspect).roundToDouble(), short);
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    picture.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }
}

class PhotoFramePainter extends CustomPainter {
  const PhotoFramePainter(this.frame);

  final PhotoFrame frame;

  @override
  void paint(Canvas canvas, Size size) => frame.paint(canvas, size);

  @override
  bool shouldRepaint(PhotoFramePainter old) => old.frame != frame;
}
