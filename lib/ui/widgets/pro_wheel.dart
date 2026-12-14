import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../../core/design/lumora_tokens.dart';

enum ProDialAxis { iso, shutter, wb, focus }

/// Compact, unobstructed inline precision wheel for Pro Camera controls.
/// Lets the user see the live viewfinder while dialing ISO, Shutter, WB, or Focus.
class LumoraProWheel extends StatefulWidget {
  const LumoraProWheel({
    super.key,
    required this.camera,
    required this.previewActive,
    required this.iso,
    required this.shutterNs,
    required this.wbKelvin,
    required this.focusDiopters,
    required this.onChanged,
    required this.onResetAuto,
  });

  final CameraCapability camera;
  final bool previewActive;
  final double iso;
  final double shutterNs;
  final double wbKelvin;
  final double focusDiopters;
  final void Function({
    double? iso,
    double? shutterNs,
    double? wbKelvin,
    double? focusDiopters,
  }) onChanged;
  final VoidCallback onResetAuto;

  @override
  State<LumoraProWheel> createState() => _LumoraProWheelState();
}

class _LumoraProWheelState extends State<LumoraProWheel> {
  ProDialAxis _axis = ProDialAxis.iso;
  double _dragStartNormalized = 0.0;
  double _dragAccumDx = 0.0;

  bool get _supportsIso =>
      widget.camera.supportsManualSensor && widget.camera.isoRange != null;
  bool get _supportsShutter =>
      widget.camera.supportsManualSensor &&
      widget.camera.exposureTimeRangeNs != null;
  bool get _supportsWb => widget.camera.supportsManualPostProcessing;
  bool get _supportsFocus =>
      (widget.camera.minimumFocusDistanceDiopters ?? 0) > 0;

  (double min, double max, double current) _rangeFor(ProDialAxis axis) {
    switch (axis) {
      case ProDialAxis.iso:
        final minIso = _supportsIso ? widget.camera.isoRange![0].toDouble() : 50.0;
        final maxIso = _supportsIso
            ? widget.camera.isoRange![1].toDouble().clamp(minIso, 3200.0)
            : 3200.0;
        return (minIso, maxIso, widget.iso.clamp(minIso, maxIso));
      case ProDialAxis.shutter:
        final minNs = _supportsShutter
            ? widget.camera.exposureTimeRangeNs![0]
                .toDouble()
                .clamp(1000000.0, 66666666.0)
            : 1000000.0;
        final maxNs = _supportsShutter
            ? widget.camera.exposureTimeRangeNs![1]
                .toDouble()
                .clamp(minNs, 66666666.0)
            : 66666666.0;
        return (minNs, maxNs, widget.shutterNs.clamp(minNs, maxNs));
      case ProDialAxis.wb:
        return (2800.0, 7500.0, widget.wbKelvin.clamp(2800.0, 7500.0));
      case ProDialAxis.focus:
        final maxF =
            _supportsFocus ? widget.camera.minimumFocusDistanceDiopters! : 10.0;
        return (0.0, maxF, widget.focusDiopters.clamp(0.0, maxF));
    }
  }

  double get _normalizedValue {
    final (minV, maxV, curV) = _rangeFor(_axis);
    if (maxV <= minV) return 0.5;
    return ((curV - minV) / (maxV - minV)).clamp(0.0, 1.0);
  }

  void _applyNormalized(double norm) {
    final (minV, maxV, _) = _rangeFor(_axis);
    final value = minV + norm.clamp(0.0, 1.0) * (maxV - minV);
    switch (_axis) {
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

  @override
  Widget build(BuildContext context) {
    final shutterDenom = (1000000000.0 / widget.shutterNs.clamp(1000000.0, 66666666.0)).round();
    final norm = _normalizedValue;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: LumoraTokens.surface,
        borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
        border: Border.all(color: LumoraTokens.divider),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_supportsIso)
                  _AxisChip(
                    label: 'ISO ${widget.iso.round()}',
                    selected: _axis == ProDialAxis.iso,
                    onTap: () => setState(() => _axis = ProDialAxis.iso),
                  ),
                if (_supportsShutter)
                  _AxisChip(
                    label: '1/${shutterDenom}s',
                    selected: _axis == ProDialAxis.shutter,
                    onTap: () => setState(() => _axis = ProDialAxis.shutter),
                  ),
                if (_supportsWb)
                  _AxisChip(
                    label: '${widget.wbKelvin.round()}K',
                    selected: _axis == ProDialAxis.wb,
                    onTap: () => setState(() => _axis = ProDialAxis.wb),
                  ),
                if (_supportsFocus)
                  _AxisChip(
                    label: widget.focusDiopters <= 0.05
                        ? 'AF'
                        : 'MF ${widget.focusDiopters.toStringAsFixed(1)}',
                    selected: _axis == ProDialAxis.focus,
                    onTap: () => setState(() => _axis = ProDialAxis.focus),
                  ),
                _AxisChip(
                  label: 'AUTO',
                  selected: false,
                  onTap: widget.previewActive ? widget.onResetAuto : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: widget.previewActive
                ? (_) {
                    _dragStartNormalized = norm;
                    _dragAccumDx = 0.0;
                  }
                : null,
            onHorizontalDragUpdate: widget.previewActive
                ? (details) {
                    // Dragging left increases value (ruler scrolls under fixed center needle).
                    _dragAccumDx -= details.delta.dx;
                    final width = context.size?.width ?? 280.0;
                    final nextNorm =
                        (_dragStartNormalized + (_dragAccumDx / width))
                            .clamp(0.0, 1.0);
                    _applyNormalized(nextNorm);
                  }
                : null,
            onTapUp: widget.previewActive
                ? (details) {
                    final width = context.size?.width ?? 280.0;
                    final deltaFromCenter =
                        (details.localPosition.dx - (width / 2)) / width;
                    HapticFeedback.selectionClick();
                    _applyNormalized((norm + deltaFromCenter).clamp(0.0, 1.0));
                  }
                : null,
            child: SizedBox(
              height: 30,
              width: double.infinity,
              child: CustomPaint(
                painter: _PrecisionWheelPainter(
                  normalizedValue: norm,
                  enabled: widget.previewActive,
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
        onTap: () {
          HapticFeedback.selectionClick();
          onTap?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? LumoraTokens.electricVioletSoft
                : LumoraTokens.elevatedSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? LumoraTokens.electricViolet
                  : LumoraTokens.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: selected
                  ? LumoraTokens.champagneGold
                  : LumoraTokens.titaniumSilver,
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
    required this.normalizedValue,
    required this.enabled,
  });

  final double normalizedValue;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    const totalTicks = 41;
    const spacing = 12.0;
    final centerX = size.width / 2;
    final rulerSpan = (totalTicks - 1) * spacing;
    final offsetPx = normalizedValue * rulerSpan;

    for (var i = 0; i < totalTicks; i++) {
      final x = centerX + (i * spacing) - offsetPx;
      if (x < 0 || x > size.width) continue;

      final isMajor = i % 5 == 0;
      final distFromCenter = ((x - centerX).abs() / centerX).clamp(0.0, 1.0);
      final alpha = enabled ? (1.0 - distFromCenter * 0.78) : 0.25;
      final tickH = isMajor ? 16.0 : 9.0;

      final paint = Paint()
        ..color = LumoraTokens.titaniumSilver.withValues(alpha: alpha)
        ..strokeWidth = isMajor ? 1.6 : 1.0
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(
        Offset(x, size.height - tickH - 2),
        Offset(x, size.height - 2),
        paint,
      );
    }

    // Fixed center Champagne Gold main indicator
    final needlePaint = Paint()
      ..color = LumoraTokens.champagneGold.withValues(alpha: enabled ? 1.0 : 0.35)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(centerX, 2),
      Offset(centerX, size.height - 1),
      needlePaint,
    );
    canvas.drawCircle(
      Offset(centerX, 4),
      2.5,
      Paint()
        ..color =
            LumoraTokens.champagneGold.withValues(alpha: enabled ? 1.0 : 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _PrecisionWheelPainter oldDelegate) =>
      oldDelegate.normalizedValue != normalizedValue ||
      oldDelegate.enabled != enabled;
}
