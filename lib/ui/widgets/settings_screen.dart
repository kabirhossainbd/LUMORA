import 'package:flutter/material.dart';

import '../../camera/camera_contract_v1.dart';
import '../../commercial/entitlement_service.dart';
import '../lumora_theme.dart';
import 'diagnostics_sheet.dart';

class LumoraSettingsScreen extends StatefulWidget {
  const LumoraSettingsScreen({
    super.key,
    required this.gridEnabled,
    required this.captureRaw,
    required this.supportsRaw,
    required this.supports60Fps,
    required this.selectedFps,
    required this.selectedBitrate,
    required this.entitlements,
    required this.platformInfo,
    required this.report,
    required this.onGridChanged,
    required this.onRawChanged,
    required this.onVideoPresetChanged,
    required this.onEntitlementChanged,
    required this.onExportReport,
  });

  final bool gridEnabled;
  final bool captureRaw;
  final bool supportsRaw;
  final bool supports60Fps;
  final int selectedFps;
  final int selectedBitrate;
  final EntitlementService entitlements;
  final PlatformInfo? platformInfo;
  final DeviceCapabilityReport? report;
  final ValueChanged<bool> onGridChanged;
  final ValueChanged<bool> onRawChanged;
  final void Function(int fps, int bitrate) onVideoPresetChanged;
  final ValueChanged<LumoraTier> onEntitlementChanged;
  final VoidCallback onExportReport;

  @override
  State<LumoraSettingsScreen> createState() => _LumoraSettingsScreenState();
}

class _LumoraSettingsScreenState extends State<LumoraSettingsScreen> {
  late bool _grid = widget.gridEnabled;
  late bool _raw = widget.captureRaw;
  late int _fps = widget.selectedFps;
  late int _bitrate = widget.selectedBitrate;
  late bool _isPro =
      widget.entitlements.currentTier == LumoraTier.proStudio;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumoraColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumoraColors.obsidian,
        surfaceTintColor: Colors.transparent,
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Camera Settings',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: LumoraColors.textSecondary,
              ),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.videocam_outlined,
                    color: LumoraColors.accentBlue,
                  ),
                  title: const Text('Video Resolution & FPS'),
                  subtitle: Text(
                    '1080p • ${_fps}fps • ${_bitrate ~/ 1000000} Mbps',
                    style: const TextStyle(color: LumoraColors.textSecondary),
                  ),
                  trailing: DropdownButton<String>(
                    value: '${_fps}_$_bitrate',
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem(
                        value: '30_16000000',
                        child: Text('30fps • 16M'),
                      ),
                      const DropdownMenuItem(
                        value: '30_24000000',
                        child: Text('30fps • 24M'),
                      ),
                      if (widget.supports60Fps)
                        const DropdownMenuItem(
                          value: '60_24000000',
                          child: Text('60fps • 24M'),
                        ),
                    ],
                    onChanged: (val) {
                      if (val == null) return;
                      final parts = val.split('_');
                      final fps = int.parse(parts[0]);
                      final bitrate = int.parse(parts[1]);
                      setState(() {
                        _fps = fps;
                        _bitrate = bitrate;
                      });
                      widget.onVideoPresetChanged(fps, bitrate);
                    },
                  ),
                ),
                const Divider(height: 1, color: LumoraColors.hairline),
                SwitchListTile(
                  secondary: _IconBadge(
                    icon: Icons.grid_on,
                    color: LumoraColors.textSecondary,
                  ),
                  title: const Text('Grid Lines'),
                  subtitle: const Text('Rule-of-thirds viewfinder overlay'),
                  value: _grid,
                  activeThumbColor: LumoraColors.gold,
                  onChanged: (v) {
                    setState(() => _grid = v);
                    widget.onGridChanged(v);
                  },
                ),
                if (widget.supportsRaw) ...[
                  const Divider(height: 1, color: LumoraColors.hairline),
                  SwitchListTile(
                    secondary: _IconBadge(
                      icon: Icons.raw_on,
                      color: LumoraColors.gold,
                    ),
                    title: const Text('RAW DNG Capture'),
                    subtitle: const Text('Preserve uncompressed sensor data'),
                    value: _raw,
                    activeThumbColor: LumoraColors.gold,
                    onChanged: (v) {
                      setState(() => _raw = v);
                      widget.onRawChanged(v);
                    },
                  ),
                ],
                const Divider(height: 1, color: LumoraColors.hairline),
                SwitchListTile(
                  secondary: _IconBadge(
                    icon: Icons.workspace_premium,
                    color: LumoraColors.gold,
                  ),
                  title: const Text('Pro Studio Entitlement'),
                  subtitle: Text(
                    _isPro
                        ? '3D LUTs, RAW DNG, Enhance & 60fps enabled'
                        : 'Free Tier active',
                  ),
                  value: _isPro,
                  activeThumbColor: LumoraColors.gold,
                  onChanged: (v) {
                    setState(() => _isPro = v);
                    widget.onEntitlementChanged(
                      v ? LumoraTier.proStudio : LumoraTier.free,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'General',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: LumoraColors.textSecondary,
              ),
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.sd_storage_outlined,
                    color: LumoraColors.accentBlue,
                  ),
                  title: const Text('Storage Location'),
                  subtitle: const Text('Private Sandbox + Gallery Export'),
                ),
                const Divider(height: 1, color: LumoraColors.hairline),
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.memory_outlined,
                    color: LumoraColors.emerald,
                  ),
                  title: const Text('Hardware Probe & Compatibility'),
                  subtitle: Text(
                    widget.report != null
                        ? '${widget.report!.deviceModel} (${widget.report!.cameras.length} cameras)'
                        : 'Inspect runtime camera capabilities',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLumoraDiagnosticsSheet(
                    context,
                    platformInfo: widget.platformInfo,
                    report: widget.report,
                    onExportReport: widget.onExportReport,
                  ),
                ),
                const Divider(height: 1, color: LumoraColors.hairline),
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.shield_outlined,
                    color: LumoraColors.emerald,
                  ),
                  title: const Text('Privacy & Security'),
                  subtitle: const Text(
                    '100% on-device processing • Zero cloud upload',
                  ),
                ),
                const Divider(height: 1, color: LumoraColors.hairline),
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.info_outline,
                    color: LumoraColors.gold,
                  ),
                  title: const Text('About LUMORA'),
                  subtitle: Text(
                    widget.platformInfo != null
                        ? 'Engine v${widget.platformInfo!.engineVersion} • Contract v${widget.platformInfo!.contractVersion}'
                        : 'LUMORA Pro Camera',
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

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: color, size: 18),
    );
  }
}
