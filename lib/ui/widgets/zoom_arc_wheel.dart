import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_tokens.dart';

/// Smooth 60/120fps Curved Arc Focal-Length Zoom Wheel.
/// Maps device zoom [1.0 .. maxZoom] to 35mm-equivalent focal length (24mm base)
/// with RepaintBoundary isolation and inertial fling physics.
class LumoraZoomArcWheel extends StatefulWidget {
  const LumoraZoomArcWheel({
    super.key,
    required this.zoom,
    required this.maxZoom,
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

  double get _effectiveMaxZoom => widget.maxZoom.clamp(2.0, 20.0);

  double _zoomToNorm(double z) {
    final maxZ = _effectiveMaxZoom;
    if (maxZ <= 1.0) return 0.0;
    // Logarithmic curve feels natural for optical/digital focal length dialing.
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
    _lastTick = (_normNotifier.value * 36).round();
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

    final tick = (clamped * 36).round();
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
                color: Colors.black.withValues(alpha: 0.58),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: LumoraTokens.champagneGold.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                '${focalMm}mm • ${z.toStringAsFixed(1)}x',
                style: const TextStyle(
                  fontFamily: LumoraTokens.fontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: LumoraTokens.champagneGold,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            _isDragging = true;
            _flingController.stop();
          },
          onHorizontalDragUpdate: (details) {
            final nextNorm = _normNotifier.value - (details.delta.dx / 240.0);
            _updateNorm(nextNorm);
          },
          onHorizontalDragEnd: (details) {
            _isDragging = false;
            final vx = details.velocity.pixelsPerSecond.dx;
            if (vx.abs() > 45) {
              _flingController.value = _normNotifier.value;
              _flingController.animateWith(
                FrictionSimulation(0.035, _normNotifier.value, -vx / 240.0),
              );
            } else {
              _emitZoom(_normNotifier.value);
            }
          },
          child: RepaintBoundary(
            child: SizedBox(
              width: 280,
              height: 64,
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
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 2.15);
    final radius = size.height * 1.92;

    // Subtle dark curved arc backdrop
    final arcPath = Path()
      ..addArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi * 0.72,
        math.pi * 0.44,
      );
    _bgPaint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 44
      ..strokeCap = StrokeCap.round
      ..color = Colors.black.withValues(alpha: 0.56);
    canvas.drawPath(arcPath, _bgPaint);

    // Subtle rim border
    _bgPaint
      ..strokeWidth = 1.0
      ..color = Colors.white.withValues(alpha: 0.14);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius + 22),
      -math.pi * 0.72,
      math.pi * 0.44,
      false,
      _bgPaint,
    );

    const totalTicks = 37;
    const arcSpanRad = 0.76;
    final offsetRad = (normListenable.value - 0.5) * arcSpanRad;

    for (var i = 0; i < totalTicks; i++) {
      final tickNorm = i / (totalTicks - 1);
      final angle = -math.pi / 2 + (tickNorm - 0.5) * arcSpanRad - offsetRad;
      final rel = (angle + math.pi / 2).abs();
      if (rel > 0.36) continue;

      final isMajor = i % 6 == 0;
      final alpha = (1.0 - (rel / 0.36)).clamp(0.0, 1.0);
      final rInner = radius + (isMajor ? 2 : 7);
      final rOuter = radius + 17;

      _tickPaint
        ..color = LumoraTokens.titaniumSilver.withValues(alpha: alpha * 0.9)
        ..strokeWidth = isMajor ? 1.7 : 1.0;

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
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: LumoraTokens.titaniumSilver.withValues(alpha: alpha * 0.85),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final rText = radius - 9;
        final tx = center.dx + math.cos(angle) * rText - tp.width / 2;
        final ty = center.dy + math.sin(angle) * rText - tp.height / 2;
        tp.paint(canvas, Offset(tx, ty));
      }
    }

    // Fixed center Champagne Gold indicator needle
    canvas.drawLine(
      Offset(size.width / 2, center.dy - radius - 20),
      Offset(size.width / 2, center.dy - radius - 2),
      _needlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ZoomArcPainter oldDelegate) =>
      oldDelegate.maxZoom != maxZoom ||
      oldDelegate.baseFocalMm != baseFocalMm ||
      oldDelegate.normListenable != normListenable;
}
