import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_tokens.dart';

/// Wide, slim 60/120fps Curved Arc Focal-Length Zoom Wheel (1x .. 50x).
/// Matches flagship telephoto arc ergonomics with RepaintBoundary isolation
/// and inertial fling physics.
class LumoraZoomArcWheel extends StatefulWidget {
  const LumoraZoomArcWheel({
    super.key,
    required this.zoom,
    this.maxZoom = 50.0,
    required this.onZoomChanged,
    this.baseFocalMm = 24.0,
  });

  final double zoom;
  final double maxZoom;
  final ValueChanged<double> onZoomChanged;
  final double baseFocalMm;

  @override
  State<LumoraZoomArcWheel> createState() => _LumoraZoomArcWheelState();
}

class _LumoraZoomArcWheelState extends State<LumoraZoomArcWheel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flingController;
  late final ValueNotifier<double> _normNotifier;
  bool _isDragging = false;
  int _lastTick = -1;
  DateTime _lastEmitAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _trailingTimer;

  double get _effectiveMaxZoom => widget.maxZoom.clamp(2.0, 50.0);

  double _zoomToNorm(double z) {
    final maxZ = _effectiveMaxZoom;
    if (maxZ <= 1.0) return 0.0;
    return (math.log(z.clamp(1.0, maxZ)) / math.log(maxZ)).clamp(0.0, 1.0);
  }

  double _normToZoom(double n) {
    final maxZ = _effectiveMaxZoom;
    return math.pow(maxZ, n.clamp(0.0, 1.0)).toDouble().clamp(1.0, maxZ);
  }

  @override
  void initState() {
    super.initState();
    _normNotifier = ValueNotifier<double>(_zoomToNorm(widget.zoom));
    _lastTick = (_normNotifier.value * 24).round();
    _flingController = AnimationController.unbounded(vsync: this)
      ..addListener(_onFlingTick);
  }

  @override
  void didUpdateWidget(covariant LumoraZoomArcWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && !_flingController.isAnimating) {
      final ext = _zoomToNorm(widget.zoom);
      if ((ext - _normNotifier.value).abs() > 0.004) {
        _normNotifier.value = ext;
      }
    }
  }

  @override
  void dispose() {
    _trailingTimer?.cancel();
    _flingController.dispose();
    _normNotifier.dispose();
    super.dispose();
  }

  void _onFlingTick() {
    final clamped = _flingController.value.clamp(0.0, 1.0);
    if (clamped != _flingController.value) {
      _flingController.stop();
    }
    _updateNorm(clamped, forceEmit: !_flingController.isAnimating);
  }

  void _updateNorm(double nextNorm, {bool forceEmit = false}) {
    final clamped = nextNorm.clamp(0.0, 1.0);
    _normNotifier.value = clamped;

    final tick = (clamped * 24).round();
    if (tick != _lastTick) {
      _lastTick = tick;
      HapticFeedback.selectionClick();
    }

    final now = DateTime.now();
    if (forceEmit || now.difference(_lastEmitAt).inMilliseconds >= 32) {
      _trailingTimer?.cancel();
      _emitZoom(clamped);
    } else {
      _trailingTimer?.cancel();
      _trailingTimer = Timer(const Duration(milliseconds: 36), () {
        if (mounted) _emitZoom(_normNotifier.value);
      });
    }
  }

  void _emitZoom(double norm) {
    _lastEmitAt = DateTime.now();
    widget.onZoomChanged(_normToZoom(norm));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _normNotifier,
          builder: (context, norm, _) {
            final z = _normToZoom(norm);
            final focalMm = (widget.baseFocalMm * z).round();
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: LumoraTokens.glassDark,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: LumoraTokens.glassBorder),
              ),
              child: Text(
                '${focalMm}mm  •  ${z.toStringAsFixed(1)}x',
                style: const TextStyle(
                  fontFamily: LumoraTokens.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: LumoraTokens.champagneGold,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 2),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _isDragging = true;
            _flingController.stop();
          },
          onHorizontalDragUpdate: (details) {
            final width = context.size?.width ?? 340.0;
            final nextNorm =
                _normNotifier.value - (details.delta.dx / (width * 0.95));
            _updateNorm(nextNorm);
          },
          onHorizontalDragEnd: (details) {
            _isDragging = false;
            final width = context.size?.width ?? 340.0;
            final vx = details.velocity.pixelsPerSecond.dx;
            if (vx.abs() > 45) {
              _flingController.value = _normNotifier.value;
              _flingController.animateWith(
                FrictionSimulation(
                  0.032,
                  _normNotifier.value,
                  -vx / (width * 0.95),
                ),
              );
            } else {
              _emitZoom(_normNotifier.value);
            }
          },
          child: RepaintBoundary(
            child: SizedBox(
              width: double.infinity,
              height: 82,
              child: CustomPaint(
                painter: _ZoomArcPainter(
                  normListenable: _normNotifier,
                  maxZoom: _effectiveMaxZoom,
                  baseFocalMm: widget.baseFocalMm,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ZoomArcPainter extends CustomPainter {
  _ZoomArcPainter({
    required this.normListenable,
    required this.maxZoom,
    required this.baseFocalMm,
  }) : super(repaint: normListenable);

  final ValueNotifier<double> normListenable;
  final double maxZoom;
  final double baseFocalMm;

  final Paint _bgPaint = Paint();
  final Paint _tickPaint = Paint()..strokeCap = StrokeCap.round;
  final Paint _needlePaint = Paint()
    ..color = LumoraTokens.champagneGold
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 2.55);
    final radius = size.height * 2.36;

    // Wide, slim semi-transparent dark curved arc band
    _bgPaint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 38
      ..strokeCap = StrokeCap.round
      ..color = Colors.black.withValues(alpha: 0.44);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi * 0.74,
      math.pi * 0.48,
      false,
      _bgPaint,
    );

    // Subtle thin top arc rim
    _bgPaint
      ..strokeWidth = 0.9
      ..color = Colors.white.withValues(alpha: 0.16);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius + 19),
      -math.pi * 0.74,
      math.pi * 0.48,
      false,
      _bgPaint,
    );

    // Well-spaced ticks (not crowded) across wide arc
    const totalTicks = 25;
    const arcSpanRad = 1.08;
    final offsetRad = (normListenable.value - 0.5) * arcSpanRad;

    for (var i = 0; i < totalTicks; i++) {
      final tickNorm = i / (totalTicks - 1);
      final angle = -math.pi / 2 + (tickNorm - 0.5) * arcSpanRad - offsetRad;
      final rel = (angle + math.pi / 2).abs();
      if (rel > 0.44) continue;

      final isMajor = i % 4 == 0;
      final alpha = (1.0 - (rel / 0.44)).clamp(0.0, 1.0);
      final rInner = radius + (isMajor ? 5 : 9);
      final rOuter = radius + 17;

      _tickPaint
        ..color = Colors.white.withValues(alpha: alpha * 0.85)
        ..strokeWidth = isMajor ? 1.5 : 1.0;

      canvas.drawLine(
        Offset(
          center.dx + math.cos(angle) * rInner,
          center.dy + math.sin(angle) * rInner,
        ),
        Offset(
          center.dx + math.cos(angle) * rOuter,
          center.dy + math.sin(angle) * rOuter,
        ),
        _tickPaint,
      );

      if (isMajor) {
        final z = math.pow(maxZoom, tickNorm).toDouble();
        final mm = (baseFocalMm * z).round();
        final tp = TextPainter(
          text: TextSpan(
            text: '$mm',
            style: TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: alpha * 0.88),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final rText = radius - 8;
        final tx = center.dx + math.cos(angle) * rText - tp.width / 2;
        final ty = center.dy + math.sin(angle) * rText - tp.height / 2;
        tp.paint(canvas, Offset(tx, ty));
      }
    }

    // Fixed center Champagne Gold indicator tick
    canvas.drawLine(
      Offset(size.width / 2, center.dy - radius - 18),
      Offset(size.width / 2, center.dy - radius - 3),
      _needlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ZoomArcPainter oldDelegate) =>
      oldDelegate.maxZoom != maxZoom ||
      oldDelegate.baseFocalMm != baseFocalMm ||
      oldDelegate.normListenable != normListenable;
}
