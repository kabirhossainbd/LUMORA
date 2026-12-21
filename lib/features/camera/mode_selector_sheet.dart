import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../core/design/lumora_tokens.dart';

enum LumoraCameraMode {
  photo('Photo', 'High-res capture', LumoraIcons.camera, true),
  pro('Pro', 'Manual sensor control', LumoraIcons.tune, true),
  video('Video', 'Hardware-encoded MP4', LumoraIcons.video, true),
  portrait('Portrait', 'Live GPU bokeh blur', LumoraIcons.portrait, true),
  night('Night', 'Low-light + C++ denoise', LumoraIcons.night, true),
  slowMo('Slow Motion', '60fps high-speed MP4', LumoraIcons.slowMo, true),
  macro('Macro', 'Close-focus lens lock', LumoraIcons.macro, true),
  timeLapse('Time Lapse', 'Interval capture', LumoraIcons.timeLapse, false),
  panorama('Panorama', 'Wide stitch capture', LumoraIcons.panorama, false);

  const LumoraCameraMode(
    this.label,
    this.subtitle,
    this.icon,
    this.isImplemented,
  );

  final String label;
  final String subtitle;
  final IconData icon;
  final bool isImplemented;
}

Future<void> showModeSelectorSheet(
  BuildContext context, {
  required LumoraCameraMode activeMode,
  required ValueChanged<LumoraCameraMode> onSelectMode,
  bool supportsMacro = false,
  bool supportsSlowMo = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: LumoraTokens.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(LumoraTokens.radiusSheet),
      ),
    ),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: _ModeGridContent(
          activeMode: activeMode,
          supportsMacro: supportsMacro,
          supportsSlowMo: supportsSlowMo,
          showHeader: true,
          onSelect: (mode) {
            Navigator.of(ctx).pop();
            onSelectMode(mode);
          },
        ),
      ),
    ),
  );
}

class LumoraModeSelectorScreen extends StatelessWidget {
  const LumoraModeSelectorScreen({
    super.key,
    required this.activeMode,
    required this.onSelectMode,
    this.supportsMacro = false,
    this.supportsSlowMo = false,
  });

  final LumoraCameraMode activeMode;
  final ValueChanged<LumoraCameraMode> onSelectMode;
  final bool supportsMacro;
  final bool supportsSlowMo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumoraTokens.obsidianBlack,
      appBar: AppBar(
        backgroundColor: LumoraTokens.obsidianBlack,
        surfaceTintColor: Colors.transparent,
        title: const Text('Select Mode', style: LumoraTokens.titleMedium),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: _ModeGridContent(
            activeMode: activeMode,
            supportsMacro: supportsMacro,
            supportsSlowMo: supportsSlowMo,
            showHeader: false,
            onSelect: (mode) {
              Navigator.of(context).pop();
              onSelectMode(mode);
            },
          ),
        ),
      ),
    );
  }
}

class _ModeGridContent extends StatelessWidget {
  const _ModeGridContent({
    required this.activeMode,
    required this.supportsMacro,
    required this.supportsSlowMo,
    required this.showHeader,
    required this.onSelect,
  });

  final LumoraCameraMode activeMode;
  final bool supportsMacro;
  final bool supportsSlowMo;
  final bool showHeader;
  final ValueChanged<LumoraCameraMode> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Select Mode', style: LumoraTokens.titleMedium),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(LumoraIcons.close),
              ),
            ],
          ),
          const SizedBox(height: LumoraTokens.md),
        ],
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.96,
          ),
          itemCount: LumoraCameraMode.values.length,
          itemBuilder: (ctx, i) {
            final mode = LumoraCameraMode.values[i];
            final selected = mode == activeMode;
            final hardwareSupported = switch (mode) {
              LumoraCameraMode.macro => supportsMacro,
              LumoraCameraMode.slowMo => supportsSlowMo,
              _ => true,
            };
            final enabled = mode.isImplemented && hardwareSupported;

            return InkWell(
              onTap: enabled ? () => onSelect(mode) : null,
              borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
              child: Opacity(
                opacity: enabled ? 1.0 : 0.42,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: selected
                        ? LumoraTokens.primaryAccentSoft
                        : LumoraTokens.elevatedSurface,
                    borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
                    border: Border.all(
                      color: selected
                          ? LumoraTokens.primaryAccent
                          : LumoraTokens.divider,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        mode.icon,
                        color: selected
                            ? LumoraTokens.primaryAccent
                            : LumoraTokens.primaryText,
                        size: 24,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        mode.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? LumoraTokens.primaryAccent
                              : LumoraTokens.primaryText,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        enabled ? mode.subtitle : 'Hardware / Phase 2+',
                        style: const TextStyle(
                          fontSize: 9,
                          color: LumoraTokens.secondaryText,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
