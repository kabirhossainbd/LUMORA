import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/camera_contract_v1.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../../ui/widgets/diagnostics_sheet.dart';

/// A camera option that is on or off.
class SettingToggle {
  const SettingToggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
}

class LumoraSettingsScreen extends StatefulWidget {
  const LumoraSettingsScreen({
    super.key,
    required this.photo,
    required this.viewfinder,
    required this.prefs,
    required this.isPro,
    required this.onOpenPremium,
    required this.platformInfo,
    required this.report,
    required this.onExportReport,
  });

  final List<SettingToggle> photo;
  final List<SettingToggle> viewfinder;
  final AppPrefsStatus prefs;
  final bool Function() isPro;
  final Future<void> Function(BuildContext context) onOpenPremium;
  final PlatformInfo? platformInfo;
  final DeviceCapabilityReport? report;
  final VoidCallback onExportReport;

  @override
  State<LumoraSettingsScreen> createState() => _LumoraSettingsScreenState();
}

class _LumoraSettingsScreenState extends State<LumoraSettingsScreen> {
  late final Map<SettingToggle, bool> _values = {
    for (final t in [...widget.photo, ...widget.viewfinder]) t: t.value,
  };

  String? get _storage {
    final prefs = widget.prefs;
    if (prefs.storageTotalBytes <= 0) return null;
    String gb(int bytes) => (bytes / 1e9).toStringAsFixed(0);
    final free = prefs.storageTotalBytes - prefs.storageUsedBytes;
    return '${gb(free)} GB free of ${gb(prefs.storageTotalBytes)} GB';
  }

  Widget _toggle(SettingToggle toggle) => _Row(
    icon: toggle.icon,
    title: toggle.title,
    subtitle: toggle.subtitle,
    toggled: _values[toggle],
    trailing: LumoraSwitch(value: _values[toggle]!),
    onTap: () {
      final next = !_values[toggle]!;
      setState(() => _values[toggle] = next);
      toggle.onChanged(next);
    },
  );

  @override
  Widget build(BuildContext context) {
    final storage = _storage;
    final info = widget.platformInfo;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          LumoraReveal(
            child: LumoraPress(
              scale: 0.98,
              onTap: () async {
                await widget.onOpenPremium(context);
                if (mounted) setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: LumoraColors.rose,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LUMORA Pro',
                            style: LumoraText.title.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.isPro()
                                ? 'Active. Every look is unlocked.'
                                : 'Unlock every look.',
                            style: LumoraText.label.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(LumoraIcons.arrowRight, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
          if (widget.photo.isNotEmpty)
            LumoraReveal(
              index: 1,
              child: _Group(
                title: 'Photo',
                children: widget.photo.map(_toggle).toList(),
              ),
            ),
          LumoraReveal(
            index: 2,
            child: _Group(
              title: 'Viewfinder',
              children: widget.viewfinder.map(_toggle).toList(),
            ),
          ),
          LumoraReveal(
            index: 3,
            child: _Group(
              title: 'About',
              children: [
                const _Row(
                  icon: LumoraIcons.lock,
                  title: 'Private by design',
                  subtitle: 'Photos are edited on this phone, never uploaded.',
                ),
                if (storage != null)
                  _Row(
                    icon: LumoraIcons.hardDrives,
                    title: 'Storage',
                    subtitle: storage,
                  ),
                _Row(
                  icon: LumoraIcons.aperture,
                  title: 'Camera details',
                  subtitle: widget.report == null
                      ? 'Open the camera once to read them.'
                      : widget.report!.deviceModel,
                  trailing: const Icon(
                    LumoraIcons.caretRight,
                    color: LumoraColors.onPaperMuted,
                  ),
                  onTap: () => showLumoraDiagnosticsSheet(
                    context,
                    platformInfo: info,
                    report: widget.report,
                    onExportReport: widget.onExportReport,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 26, 6, 10),
        child: Text(title, style: LumoraText.title.copyWith(fontSize: 16)),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          color: LumoraColors.card,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: children),
        ),
      ),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.toggled,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 23, color: LumoraColors.rose),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: LumoraText.label.copyWith(
                    fontSize: 15,
                    color: LumoraColors.onPaper,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: LumoraText.body.copyWith(
                    fontSize: 12.5,
                    color: LumoraColors.onPaperMuted,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
    if (onTap == null) return row;
    return MergeSemantics(
      child: Semantics(
        toggled: toggled,
        child: LumoraPress(onTap: onTap, scale: 0.98, child: row),
      ),
    );
  }
}
