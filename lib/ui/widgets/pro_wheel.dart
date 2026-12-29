import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';

enum ProDialAxis { ev, iso, shutter, wb, focus }

/// Compact, unobstructed inline precision wheel for Pro Camera controls.
/// Uses a fixed center needle and a 60/120fps RepaintBoundary
/// scrolling ruler with fling inertia so dialing feels effortless.
class LumoraProWheel extends StatefulWidget {
  const LumoraProWheel({
    super.key,
    required this.camera,
    required this.previewActive,
    required this.iso,
    required this.shutterNs,
    required this.wbKelvin,
    required this.focusDiopters,
    this.ev = 0.0,
    required this.onChanged,
    required this.onResetAuto,
  });

  final CameraCapability camera;
  final bool previewActive;
  final double iso;
  final double shutterNs;
  final double wbKelvin;
  final double focusDiopters;
  final double ev;
  final void Function({
    double? ev,
    double? iso,
    double? shutterNs,
    double? wbKelvin,
    double? focusDiopters,
  })
  onChanged;
  final VoidCallback onResetAuto;

  @override
  State<LumoraProWheel> createState() => _LumoraProWheelState();
}

class _LumoraProWheelState extends State<LumoraProWheel>
    with SingleTickerProviderStateMixin {
  static const int _totalTicks = 61;
  static const double _tickSpacing = 11.0;
  static const double _rulerSpan = (_totalTicks - 1) * _tickSpacing;

  ProDialAxis _axis = ProDialAxis.iso;
  late final AnimationController _flingController;
  late final ValueNotifier<double> _normNotifier;
  bool _isDragging = false;
  int _lastTickIndex = -1;
  DateTime _lastEmitAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _trailingEmitTimer;

  bool get _supportsIso =>
      widget.camera.supportsManualSensor && widget.camera.isoRange != null;
  bool get _supportsShutter =>
      widget.camera.supportsManualSensor &&
      widget.camera.exposureTimeRangeNs != null;
  bool get _supportsWb => widget.camera.supportsManualPostProcessing;
  bool get _supportsFocus =>
      (widget.camera.minimumFocusDistanceDiopters ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    _normNotifier = ValueNotifier<double>(_computeNormalized(_axis));
    _lastTickIndex = (_normNotifier.value * (_totalTicks - 1)).round();
    _flingController = AnimationController.unbounded(vsync: this)
      ..addListener(_onFlingTick);
  }

  @override
  void didUpdateWidget(covariant LumoraProWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && !_flingController.isAnimating) {
      final externalNorm = _computeNormalized(_axis);
      if ((externalNorm - _normNotifier.value).abs() > 0.002) {
        _normNotifier.value = externalNorm;
      }
    }
  }

  @override
  void dispose() {
    _trailingEmitTimer?.cancel();
    _flingController.dispose();
    _normNotifier.dispose();
    super.dispose();
  }

  (double min, double max, double current) _rangeFor(ProDialAxis axis) {
    switch (axis) {
      case ProDialAxis.ev:
        return (-2.0, 2.0, widget.ev.clamp(-2.0, 2.0));
      case ProDialAxis.iso:
        final minIso = _supportsIso
            ? widget.camera.isoRange![0].toDouble()
            : 50.0;
        final maxIso = _supportsIso
            ? widget.camera.isoRange![1].toDouble().clamp(minIso, 3200.0)
            : 3200.0;
        return (minIso, maxIso, widget.iso.clamp(minIso, maxIso));
      case ProDialAxis.shutter:
        final minNs = _supportsShutter
            ? widget.camera.exposureTimeRangeNs![0].toDouble().clamp(
                1000000.0,
                66666666.0,
              )
            : 1000000.0;
        final maxNs = _supportsShutter
            ? widget.camera.exposureTimeRangeNs![1].toDouble().clamp(
                minNs,
                66666666.0,
              )
            : 66666666.0;
        return (minNs, maxNs, widget.shutterNs.clamp(minNs, maxNs));
      case ProDialAxis.wb:
        return (2800.0, 7500.0, widget.wbKelvin.clamp(2800.0, 7500.0));
      case ProDialAxis.focus:
        final maxF = _supportsFocus
            ? widget.camera.minimumFocusDistanceDiopters!
            : 10.0;
        return (0.0, maxF, widget.focusDiopters.clamp(0.0, maxF));
    }
  }

  double _computeNormalized(ProDialAxis axis) {
    final (minV, maxV, curV) = _rangeFor(axis);
    if (maxV <= minV) return 0.5;
    return ((curV - minV) / (maxV - minV)).clamp(0.0, 1.0);
  }

  double _valueForNorm(ProDialAxis axis, double norm) {
    final (minV, maxV, _) = _rangeFor(axis);
    return minV + norm.clamp(0.0, 1.0) * (maxV - minV);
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

    final tickIndex = (clamped * (_totalTicks - 1)).round();
    if (tickIndex != _lastTickIndex) {
      _lastTickIndex = tickIndex;
      HapticFeedback.selectionClick();
    }

    final now = DateTime.now();
    if (forceEmit || now.difference(_lastEmitAt).inMilliseconds >= 50) {
      _trailingEmitTimer?.cancel();
      _emitValue(clamped);
    } else {
      _trailingEmitTimer?.cancel();
      _trailingEmitTimer = Timer(const Duration(milliseconds: 55), () {
        if (mounted) _emitValue(_normNotifier.value);
      });
    }
  }

  void _emitValue(double norm) {
    _lastEmitAt = DateTime.now();
    final value = _valueForNorm(_axis, norm);
    switch (_axis) {
      case ProDialAxis.ev:
        widget.onChanged(ev: value);
      case ProDialAxis.iso:
        widget.onChanged(iso: value);
      case ProDialAxis.shutter:
        widget.onChanged(shutterNs: value);
      case ProDialAxis.wb:
        widget.onChanged(wbKelvin: value);
      case ProDialAxis.focus:
        widget.onChanged(focusDiopters: value);
    }
  }

  void _selectAxis(ProDialAxis axis) {
    _flingController.stop();
    HapticFeedback.selectionClick();
    setState(() => _axis = axis);
    final n = _computeNormalized(axis);
    _normNotifier.value = n;
    _lastTickIndex = (n * (_totalTicks - 1)).round();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: LumoraColors.veilStrong,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: _normNotifier,
            builder: (context, norm, _) {
              final evVal = _axis == ProDialAxis.ev
                  ? _valueForNorm(ProDialAxis.ev, norm)
                  : widget.ev;
              final isoVal = _axis == ProDialAxis.iso
                  ? _valueForNorm(ProDialAxis.iso, norm)
                  : widget.iso;
              final shutterVal = _axis == ProDialAxis.shutter
                  ? _valueForNorm(ProDialAxis.shutter, norm)
                  : widget.shutterNs;
              final wbVal = _axis == ProDialAxis.wb
                  ? _valueForNorm(ProDialAxis.wb, norm)
                  : widget.wbKelvin;
              final focusVal = _axis == ProDialAxis.focus
                  ? _valueForNorm(ProDialAxis.focus, norm)
                  : widget.focusDiopters;
              final shutterDenom =
                  (1000000000.0 / shutterVal.clamp(1000000.0, 66666666.0))
                      .round();

              return Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _AxisChip(
                            label:
                                'EV ${evVal >= 0 ? '+' : ''}${evVal.toStringAsFixed(1)}',
                            selected: _axis == ProDialAxis.ev,
                            onTap: () => _selectAxis(ProDialAxis.ev),
                          ),
                          if (_supportsIso)
                            _AxisChip(
                              label: 'ISO ${isoVal.round()}',
                              selected: _axis == ProDialAxis.iso,
                              onTap: () => _selectAxis(ProDialAxis.iso),
                            ),
                          if (_supportsShutter)
                            _AxisChip(
                              label: '1/${shutterDenom}s',
                              selected: _axis == ProDialAxis.shutter,
                              onTap: () => _selectAxis(ProDialAxis.shutter),
                            ),
                          if (_supportsWb)
                            _AxisChip(
                              label: '${wbVal.round()}K',
                              selected: _axis == ProDialAxis.wb,
                              onTap: () => _selectAxis(ProDialAxis.wb),
                            ),
                          if (_supportsFocus)
                            _AxisChip(
                              label: focusVal <= 0.05
                                  ? 'AF'
                                  : 'MF ${focusVal.toStringAsFixed(1)}',
                              selected: _axis == ProDialAxis.focus,
                              onTap: () => _selectAxis(ProDialAxis.focus),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // Always in reach, whatever the row scrolls to.
                  LumoraPress(
                    onTap: widget.previewActive ? widget.onResetAuto : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 9,
                      ),
                      child: Text(
                        'Auto',
                        style: LumoraText.label.copyWith(
                          color: LumoraColors.peach,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: widget.previewActive
                ? (_) {
                    _isDragging = true;
                    _flingController.stop();
                  }
                : null,
            onHorizontalDragUpdate: widget.previewActive
                ? (details) {
                    // 1:1 pixel tracking against the ruler span for crisp response.
                    final nextNorm =
                        _normNotifier.value - (details.delta.dx / _rulerSpan);
                    _updateNorm(nextNorm);
                  }
                : null,
            onHorizontalDragEnd: widget.previewActive
                ? (details) {
                    _isDragging = false;
                    final vx = details.velocity.pixelsPerSecond.dx;
                    if (vx.abs() > 40) {
                      final normVelocity = -vx / _rulerSpan;
                      _flingController.value = _normNotifier.value;
                      _flingController.animateWith(
                        FrictionSimulation(
                          0.035,
                          _normNotifier.value,
                          normVelocity,
                        ),
                      );
                    } else {
                      _emitValue(_normNotifier.value);
                    }
                  }
                : null,
            onTapUp: widget.previewActive
                ? (details) {
                    final box = context.findRenderObject() as RenderBox?;
                    final width = box?.size.width ?? 280.0;
                    final dxFromCenter = details.localPosition.dx - (width / 2);
                    final target =
                        (_normNotifier.value + (dxFromCenter / _rulerSpan))
                            .clamp(0.0, 1.0);
                    _flingController.value = _normNotifier.value;
                    _flingController.animateTo(
                      target,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                    );
                  }
                : null,
            child: RepaintBoundary(
              child: SizedBox(
                height: 32,
                width: double.infinity,
                child: CustomPaint(
                  painter: _PrecisionWheelPainter(
                    normListenable: _normNotifier,
                    enabled: widget.previewActive,
                    totalTicks: _totalTicks,
                    tickSpacing: _tickSpacing,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AxisChip extends StatelessWidget {
  const _AxisChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? Colors.white : LumoraColors.inkHigh,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: selected ? Colors.white : LumoraColors.inkHigh,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: LumoraText.numberFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? LumoraColors.onPaper : LumoraColors.onInk,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrecisionWheelPainter extends CustomPainter {
  _PrecisionWheelPainter({
    required this.normListenable,
    required this.enabled,
    required this.totalTicks,
    required this.tickSpacing,
  }) : super(repaint: normListenable);

  final ValueNotifier<double> normListenable;
  final bool enabled;
  final int totalTicks;
  final double tickSpacing;

  final Paint _tickPaint = Paint()..strokeCap = StrokeCap.round;
  final Paint _needlePaint = Paint()
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round;
  final Paint _dotPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final rulerSpan = (totalTicks - 1) * tickSpacing;
    final offsetPx = normListenable.value * rulerSpan;

    for (var i = 0; i < totalTicks; i++) {
      final x = centerX + (i * tickSpacing) - offsetPx;
      if (x < 0 || x > size.width) continue;

      final isMajor = i % 5 == 0;
      final distFromCenter = ((x - centerX).abs() / centerX).clamp(0.0, 1.0);
      final alpha = enabled ? (1.0 - distFromCenter * 0.78) : 0.25;
      final tickH = isMajor ? 16.0 : 9.0;

      _tickPaint
        ..color = LumoraColors.onInkMuted.withValues(alpha: alpha)
        ..strokeWidth = isMajor ? 1.6 : 1.0;

      canvas.drawLine(
        Offset(x, size.height - tickH - 2),
        Offset(x, size.height - 2),
        _tickPaint,
      );
    }

    final needleColor = LumoraColors.rose.withValues(
      alpha: enabled ? 1.0 : 0.35,
    );
    _needlePaint.color = needleColor;
    _dotPaint.color = needleColor;

    canvas.drawLine(
      Offset(centerX, 2),
      Offset(centerX, size.height - 1),
      _needlePaint,
    );
    canvas.drawCircle(Offset(centerX, 4), 2.5, _dotPaint);
  }

  @override
  bool shouldRepaint(covariant _PrecisionWheelPainter oldDelegate) =>
      oldDelegate.enabled != enabled ||
      oldDelegate.normListenable != normListenable;
}
