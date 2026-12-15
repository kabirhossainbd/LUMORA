import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../camera/camera_contract_v1.dart';
import '../../commercial/entitlement_service.dart';
import '../../core/design/lumora_tokens.dart';
import '../lumora_theme.dart';
import 'diagnostics_sheet.dart';

class LumoraSettingsScreen extends StatefulWidget {
  const LumoraSettingsScreen({
    super.key,
    required this.gridEnabled,
    required this.focusPeakingEnabled,
    required this.zebrasEnabled,
    required this.levelEnabled,
    required this.captureRaw,
    required this.supportsRaw,
    required this.supports60Fps,
    required this.selectedFps,
    required this.selectedBitrate,
    required this.entitlements,
    required this.platformInfo,
    required this.report,
    required this.onGridChanged,
    required this.onFocusPeakingChanged,
    required this.onZebrasChanged,
    required this.onLevelChanged,
    required this.onRawChanged,
    required this.onVideoPresetChanged,
    required this.onEntitlementChanged,
    required this.onExportReport,
  });

  final bool gridEnabled;
  final bool focusPeakingEnabled;
  final bool zebrasEnabled;
  final bool levelEnabled;
  final bool captureRaw;
  final bool supportsRaw;
  final bool supports60Fps;
  final int selectedFps;
  final int selectedBitrate;
  final EntitlementService entitlements;
  final PlatformInfo? platformInfo;
  final DeviceCapabilityReport? report;
  final ValueChanged<bool> onGridChanged;
  final ValueChanged<bool> onFocusPeakingChanged;
  final ValueChanged<bool> onZebrasChanged;
  final ValueChanged<bool> onLevelChanged;
  final ValueChanged<bool> onRawChanged;
  final void Function(int fps, int bitrate) onVideoPresetChanged;
  final ValueChanged<LumoraTier> onEntitlementChanged;
  final VoidCallback onExportReport;

  @override
  State<LumoraSettingsScreen> createState() => _LumoraSettingsScreenState();
}

class _LumoraSettingsScreenState extends State<LumoraSettingsScreen> {
  late bool _grid = widget.gridEnabled;
  late bool _focusPeaking = widget.focusPeakingEnabled;
  late bool _zebras = widget.zebrasEnabled;
  late bool _level = widget.levelEnabled;
  late bool _raw = widget.captureRaw;
  late int _fps = widget.selectedFps;
  late int _bitrate = widget.selectedBitrate;
  late bool _isPro =
      widget.entitlements.currentTier == LumoraTier.proStudio;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumoraTokens.obsidianBlack,
      appBar: AppBar(
        backgroundColor: LumoraTokens.obsidianBlack,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Settings',
          style: TextStyle(
            fontFamily: LumoraTokens.fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const _SectionHeader('CAPTURE & VIDEO'),
          _SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _IconBadge(
                          icon: Icons.videocam_outlined,
                          color: LumoraTokens.champagneGold,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Video Encoding Preset',
                                style: TextStyle(
                                  fontFamily: LumoraTokens.fontFamily,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: LumoraTokens.pureWhite,
                                ),
                              ),
                              Text(
                                '1080p H.264 • ${_fps}fps • ${_bitrate ~/ 1000000} Mbps',
                                style: const TextStyle(
                                  fontFamily: LumoraTokens.fontFamily,
                                  fontSize: 12,
                                  color: LumoraTokens.secondaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _PresetChip(
                          label: '30fps • 16M',
                          selected: _fps == 30 && _bitrate == 16000000,
                          onTap: () => _selectVideoPreset(30, 16000000),
                        ),
                        _PresetChip(
                          label: '30fps • 24M',
                          selected: _fps == 30 && _bitrate == 24000000,
                          onTap: () => _selectVideoPreset(30, 24000000),
                        ),
                        if (widget.supports60Fps)
                          _PresetChip(
                            label: '60fps • 24M',
                            selected: _fps == 60 && _bitrate == 24000000,
                            onTap: () => _selectVideoPreset(60, 24000000),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.supportsRaw) ...[
                const _Hairline(),
                _LumoraSwitchTile(
                  icon: Icons.raw_on_rounded,
                  iconColor: LumoraTokens.champagneGold,
                  title: 'RAW DNG Capture',
                  subtitle: 'Save uncompressed 16-bit sensor negative',
                  value: _raw,
                  onChanged: (v) {
                    setState(() => _raw = v);
                    widget.onRawChanged(v);
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          const _SectionHeader('VIEWFINDER & PRO ASSISTS'),
          _SettingsCard(
            children: [
              _LumoraSwitchTile(
                icon: Icons.grid_on_rounded,
                iconColor: LumoraTokens.titaniumSilver,
                title: 'Rule-of-Thirds Grid',
                subtitle: '3×3 composition overlay in viewfinder',
                value: _grid,
                onChanged: (v) {
                  setState(() => _grid = v);
                  widget.onGridChanged(v);
                },
              ),
              const _Hairline(),
              _LumoraSwitchTile(
                icon: Icons.center_focus_strong_rounded,
                iconColor: LumoraTokens.champagneGold,
                title: 'GPU Focus Peaking',
                subtitle: 'Highlight sharp in-focus edges in gold',
                value: _focusPeaking,
                onChanged: (v) {
                  setState(() => _focusPeaking = v);
                  widget.onFocusPeakingChanged(v);
                },
              ),
              const _Hairline(),
              _LumoraSwitchTile(
                icon: Icons.wb_iridescent_outlined,
                iconColor: LumoraColors.crimson,
                title: 'Exposure Zebras (>94%)',
                subtitle: 'Warn on clipped highlights in preview',
                value: _zebras,
                onChanged: (v) {
                  setState(() => _zebras = v);
                  widget.onZebrasChanged(v);
                },
              ),
              const _Hairline(),
              _LumoraSwitchTile(
                icon: Icons.straighten_rounded,
                iconColor: LumoraTokens.electricViolet,
                title: 'Horizon Level Indicator',
                subtitle: 'Live accelerometer roll balance guide',
                value: _level,
                onChanged: (v) {
                  setState(() => _level = v);
                  widget.onLevelChanged(v);
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionHeader('STUDIO & HARDWARE'),
          _SettingsCard(
            children: [
              _LumoraSwitchTile(
                icon: Icons.workspace_premium_rounded,
                iconColor: LumoraTokens.champagneGold,
                title: 'Pro Studio Entitlement',
                subtitle: _isPro
                    ? '3D LUTs, RAW DNG, Enhance & 60fps unlocked'
                    : 'Free Tier active',
                value: _isPro,
                onChanged: (v) {
                  setState(() => _isPro = v);
                  widget.onEntitlementChanged(
                    v ? LumoraTier.proStudio : LumoraTier.free,
                  );
                },
              ),
              const _Hairline(),
              ListTile(
                leading: _IconBadge(
                  icon: Icons.memory_outlined,
                  color: LumoraColors.emerald,
                ),
                title: const Text(
                  'Hardware Probe & Compatibility',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                subtitle: Text(
                  widget.report != null
                      ? '${widget.report!.deviceModel} (${widget.report!.cameras.length} cameras)'
                      : 'Inspect runtime Camera2 capabilities',
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: LumoraTokens.titaniumSilver,
                ),
                onTap: () => showLumoraDiagnosticsSheet(
                  context,
                  platformInfo: widget.platformInfo,
                  report: widget.report,
                  onExportReport: widget.onExportReport,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _SectionHeader('STORAGE & PRIVACY'),
          _SettingsCard(
            children: [
              ListTile(
                leading: _IconBadge(
                  icon: Icons.sd_storage_outlined,
                  color: LumoraTokens.titaniumSilver,
                ),
                title: const Text(
                  'Storage Location',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                subtitle: const Text(
                  'Private App Sandbox + Device Gallery Export',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
              ),
              const _Hairline(),
              ListTile(
                leading: _IconBadge(
                  icon: Icons.shield_outlined,
                  color: LumoraColors.emerald,
                ),
                title: const Text(
                  'Privacy & Security',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                subtitle: const Text(
                  '100% on-device C++17 processing • Zero cloud upload',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
              ),
              const _Hairline(),
              ListTile(
                leading: _IconBadge(
                  icon: Icons.info_outline_rounded,
                  color: LumoraTokens.champagneGold,
                ),
                title: const Text(
                  'About LUMORA',
                  style: TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: LumoraTokens.pureWhite,
                  ),
                ),
                subtitle: Text(
                  widget.platformInfo != null
                      ? 'Engine v${widget.platformInfo!.engineVersion} • Contract v${widget.platformInfo!.contractVersion}'
                      : 'LUMORA Pro Camera',
                  style: const TextStyle(
                    fontFamily: LumoraTokens.fontFamily,
                    fontSize: 12,
                    color: LumoraTokens.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _selectVideoPreset(int fps, int bitrate) {
    HapticFeedback.selectionClick();
    setState(() {
      _fps = fps;
      _bitrate = bitrate;
    });
    widget.onVideoPresetChanged(fps, bitrate);
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontFamily: LumoraTokens.fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: LumoraTokens.champagneGold,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: LumoraTokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: LumoraTokens.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return const Divider(height: 1, thickness: 1, color: LumoraTokens.divider);
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? LumoraTokens.champagneGold
              : LumoraTokens.elevatedSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? LumoraTokens.champagneGold
                : LumoraTokens.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: LumoraTokens.fontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected
                ? LumoraTokens.obsidianBlack
                : LumoraTokens.titaniumSilver,
          ),
        ),
      ),
    );
  }
}

/// High-contrast custom toggle row so ON/OFF state is unmistakable on dark surfaces.
class _LumoraSwitchTile extends StatelessWidget {
  const _LumoraSwitchTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            _IconBadge(icon: icon, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: LumoraTokens.pureWhite,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 12,
                      color: LumoraTokens.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: 50,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: value
                    ? LumoraTokens.champagneGold
                    : LumoraTokens.elevatedSurface,
                border: Border.all(
                  color: value
                      ? LumoraTokens.champagneGold
                      : LumoraTokens.titaniumSilver.withValues(alpha: 0.45),
                  width: 1.4,
                ),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment:
                    value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: value
                        ? LumoraTokens.obsidianBlack
                        : LumoraTokens.titaniumSilver,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 19),
    );
  }
}
