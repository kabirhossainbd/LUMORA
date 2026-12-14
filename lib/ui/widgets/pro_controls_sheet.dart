import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../lumora_theme.dart';

class ProControlValues {
  const ProControlValues({
    required this.iso,
    required this.shutterNs,
    required this.focusDiopters,
    required this.wbKelvin,
  });

  final double iso;
  final double shutterNs;
  final double focusDiopters;
  final double wbKelvin;
}

Future<void> showProControlsSheet(
  BuildContext context, {
  required CameraCapability camera,
  required ProControlValues initialValues,
  required void Function(ProControlValues values) onLiveUpdate,
  required VoidCallback onResetAuto,
}) {
  var iso = initialValues.iso;
  var shutterNs = initialValues.shutterNs;
  var focus = initialValues.focusDiopters;
  var wb = initialValues.wbKelvin;

  final supportsIso = camera.supportsManualSensor && camera.isoRange != null;
  final supportsShutter =
      camera.supportsManualSensor && camera.exposureTimeRangeNs != null;
  final supportsFocus = (camera.minimumFocusDistanceDiopters ?? 0) > 0;
  final supportsWb = camera.supportsManualPostProcessing;

  final minIso = supportsIso ? camera.isoRange![0].toDouble() : 50.0;
  final maxIso =
      supportsIso ? camera.isoRange![1].toDouble().clamp(minIso, 3200.0) : 3200.0;
  iso = iso.clamp(minIso, maxIso);

  final minNs = supportsShutter
      ? camera.exposureTimeRangeNs![0].toDouble().clamp(1000000.0, 66666666.0)
      : 1000000.0;
  final maxNs = supportsShutter
      ? camera.exposureTimeRangeNs![1].toDouble().clamp(minNs, 66666666.0)
      : 66666666.0;
  shutterNs = shutterNs.clamp(minNs, maxNs);

  final maxFocus = supportsFocus ? camera.minimumFocusDistanceDiopters! : 10.0;
  focus = focus.clamp(0.0, maxFocus);
  wb = wb.clamp(2800.0, 7500.0);

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: LumoraColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final shutterDenom = (1000000000.0 / shutterNs).round();
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Pro Controls',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: LumoraColors.textPrimary,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close, color: LumoraColors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _TelemetryBadge(
                    icon: Icons.iso,
                    label: 'ISO',
                    value: '${iso.round()}',
                    active: supportsIso,
                  ),
                  _TelemetryBadge(
                    icon: Icons.shutter_speed,
                    label: 'Shutter',
                    value: '1/$shutterDenom',
                    active: supportsShutter,
                  ),
                  _TelemetryBadge(
                    icon: Icons.wb_sunny_outlined,
                    label: 'WB',
                    value: '${wb.round()}K',
                    active: supportsWb,
                  ),
                  _TelemetryBadge(
                    icon: Icons.center_focus_strong_outlined,
                    label: 'Focus',
                    value: focus <= 0.05 ? 'AF' : focus.toStringAsFixed(1),
                    active: supportsFocus,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (supportsIso)
                _ControlSliderRow(
                  icon: Icons.brightness_6_outlined,
                  iconColor: LumoraColors.gold,
                  label: 'ISO Sensitivity',
                  minLabel: '${minIso.round()}',
                  maxLabel: '${maxIso.round()}',
                  min: minIso,
                  max: maxIso,
                  value: iso,
                  onChanged: (v) {
                    setSheetState(() => iso = v);
                    onLiveUpdate(
                      ProControlValues(
                        iso: iso,
                        shutterNs: shutterNs,
                        focusDiopters: focus,
                        wbKelvin: wb,
                      ),
                    );
                  },
                ),
              if (supportsShutter)
                _ControlSliderRow(
                  icon: Icons.contrast,
                  iconColor: LumoraColors.textPrimary,
                  label: 'Shutter Speed',
                  minLabel: '1/${(1000000000 / minNs).round()}',
                  maxLabel: '1/${(1000000000 / maxNs).round()}',
                  min: minNs,
                  max: maxNs,
                  value: shutterNs,
                  onChanged: (v) {
                    setSheetState(() => shutterNs = v);
                    onLiveUpdate(
                      ProControlValues(
                        iso: iso,
                        shutterNs: shutterNs,
                        focusDiopters: focus,
                        wbKelvin: wb,
                      ),
                    );
                  },
                ),
              if (supportsWb)
                _ControlSliderRow(
                  icon: Icons.water_drop_outlined,
                  iconColor: LumoraColors.accentBlue,
                  label: 'White Balance',
                  minLabel: '2800K',
                  maxLabel: '7500K',
                  min: 2800.0,
                  max: 7500.0,
                  value: wb,
                  onChanged: (v) {
                    setSheetState(() => wb = v);
                    onLiveUpdate(
                      ProControlValues(
                        iso: iso,
                        shutterNs: shutterNs,
                        focusDiopters: focus,
                        wbKelvin: wb,
                      ),
                    );
                  },
                ),
              if (supportsFocus)
                _ControlSliderRow(
                  icon: Icons.change_history,
                  iconColor: const Color(0xFFBF5AF2),
                  label: 'Manual Focus',
                  minLabel: '0.0',
                  maxLabel: maxFocus.toStringAsFixed(1),
                  min: 0.0,
                  max: maxFocus,
                  value: focus,
                  onChanged: (v) {
                    setSheetState(() => focus = v);
                    onLiveUpdate(
                      ProControlValues(
                        iso: iso,
                        shutterNs: shutterNs,
                        focusDiopters: focus,
                        wbKelvin: wb,
                      ),
                    );
                  },
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LumoraColors.textPrimary,
                        side: const BorderSide(color: LumoraColors.hairline),
                        backgroundColor: LumoraColors.surfaceElevated,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        onResetAuto();
                        Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Reset'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: LumoraColors.accentBlue,
                        foregroundColor: LumoraColors.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        onLiveUpdate(
                          ProControlValues(
                            iso: iso,
                            shutterNs: shutterNs,
                            focusDiopters: focus,
                            wbKelvin: wb,
                          ),
                        );
                        Navigator.of(ctx).pop();
                      },
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text(
                        'Apply',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _TelemetryBadge extends StatelessWidget {
  const _TelemetryBadge({
    required this.icon,
    required this.label,
    required this.value,
    required this.active,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: active ? 1.0 : 0.35,
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: LumoraColors.surfaceElevated,
              border: Border.all(color: LumoraColors.hairline),
            ),
            child: Icon(icon, size: 20, color: LumoraColors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: LumoraColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: LumoraColors.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlSliderRow extends StatelessWidget {
  const _ControlSliderRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.minLabel,
    required this.maxLabel,
    required this.min,
    required this.max,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String minLabel;
  final String maxLabel;
  final double min;
  final double max;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      minLabel,
                      style: const TextStyle(
                        fontSize: 10,
                        color: LumoraColors.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        min: min,
                        max: max,
                        value: value.clamp(min, max),
                        onChanged: onChanged,
                      ),
                    ),
                    Text(
                      maxLabel,
                      style: const TextStyle(
                        fontSize: 10,
                        color: LumoraColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
