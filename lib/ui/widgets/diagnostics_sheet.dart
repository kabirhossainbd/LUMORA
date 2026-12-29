import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/camera_contract_v1.dart';
import '../../core/design/lumora_tokens.dart';

void showLumoraDiagnosticsSheet(
  BuildContext context, {
  required PlatformInfo? platformInfo,
  required DeviceCapabilityReport? report,
  required VoidCallback onExportReport,
}) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: LumoraColors.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      builder: (ctx, scrollController) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: LumoraColors.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Hardware Capabilities',
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                Row(
                  children: [
                    IconButton(
                      onPressed: platformInfo == null ? null : onExportReport,
                      icon: const Icon(
                        LumoraIcons.export,
                        color: LumoraColors.rose,
                      ),
                      tooltip: 'Export Compatibility Report',
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(LumoraIcons.x),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: LumoraColors.line),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.all(16),
              children: [
                if (platformInfo != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        LumoraIcons.cpu,
                        color: LumoraColors.rose,
                      ),
                      title: Text(
                        'Engine v${platformInfo.engineVersion} • Contract v${platformInfo.contractVersion}',
                      ),
                      subtitle: Text(
                        '${platformInfo.platform.toUpperCase()} — ${platformInfo.osVersion}',
                        style: const TextStyle(
                          color: LumoraColors.onPaperMuted,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                if (report != null) ...[
                  Text(
                    'Detected Cameras (${report.cameras.length}) — ${report.deviceModel}',
                    style: Theme.of(ctx).textTheme.titleSmall
                        ?.copyWith(color: LumoraColors.onPaperMuted),
                  ),
                  const SizedBox(height: 8),
                  for (final cam in report.cameras)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Camera ${cam.cameraId} (${cam.facing.toUpperCase()}) • ${cam.hardwareLevel}',
                              style: Theme.of(ctx).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (cam.supportsManualSensor)
                                  const Chip(label: Text('Manual Sensor')),
                                if (cam.supportsManualPostProcessing)
                                  const Chip(label: Text('Manual WB')),
                                if (cam.supportsRaw)
                                  const Chip(label: Text('RAW')),
                                if (cam.supportsLogicalMultiCamera)
                                  const Chip(label: Text('Multi-Cam')),
                                if (cam.flashSupported)
                                  const Chip(label: Text('Flash')),
                              ],
                            ),
                            if (cam.isoRange != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'ISO: ${cam.isoRange![0]} – ${cam.isoRange![1]}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: LumoraColors.onPaperMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
