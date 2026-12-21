import 'package:flutter/material.dart';

import '../../commercial/entitlement_service.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_icons.dart';
import '../../core/design/lumora_tokens.dart';

class LumoraPremiumScreen extends StatefulWidget {
  const LumoraPremiumScreen({
    super.key,
    required this.entitlements,
    required this.onTierChanged,
  });

  final EntitlementService entitlements;
  final ValueChanged<LumoraTier> onTierChanged;

  @override
  State<LumoraPremiumScreen> createState() => _LumoraPremiumScreenState();
}

class _LumoraPremiumScreenState extends State<LumoraPremiumScreen> {
  late bool _isPro =
      widget.entitlements.currentTier == LumoraTier.proStudio;

  @override
  Widget build(BuildContext context) {
    const features = [
      'Advanced Manual Controls (ISO, Shutter, WB, Focus)',
      'C++17 Non-Destructive Image Enhancement',
      'Real-Time 3D .cube LUT Engine on GPU',
      'Cinematic Hardware Video Recording',
      'RAW DNG Sensor Capture & Sidecar Export',
    ];

    return Scaffold(
      backgroundColor: LumoraTokens.background,
      appBar: AppBar(
        backgroundColor: LumoraTokens.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('LUMORA Pro'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(LumoraTokens.xl),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LumoraTokens.goldGradient,
              ),
              child: const Icon(
                Icons.camera_outlined,
                color: LumoraTokens.obsidianBlack,
                size: 36,
              ),
            ),
            const SizedBox(height: LumoraTokens.lg),
            const Text('LUMORA', style: LumoraTokens.brandLogo),
            const SizedBox(height: LumoraTokens.xs),
            const Text(
              'Capture. Create. Inspire.',
              style: LumoraTokens.caption,
            ),
            const SizedBox(height: LumoraTokens.xl),
            LumoraPremiumCard(
              child: Column(
                children: [
                  for (final f in features)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: LumoraTokens.champagneGold,
                            size: 18,
                          ),
                          const SizedBox(width: LumoraTokens.md),
                          Expanded(child: Text(f, style: LumoraTokens.body)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: LumoraPremiumButton(
                label: _isPro ? 'Pro Studio Active' : 'Activate Pro Studio',
                icon: _isPro ? LumoraIcons.verified : LumoraIcons.crown,
                onPressed: () {
                  final next =
                      _isPro ? LumoraTier.free : LumoraTier.proStudio;
                  setState(() => _isPro = !_isPro);
                  widget.onTierChanged(next);
                },
              ),
            ),
            const SizedBox(height: LumoraTokens.sm),
            TextButton(
              onPressed: () {
                setState(() => _isPro = true);
                widget.onTierChanged(LumoraTier.proStudio);
              },
              child: const Text(
                'Restore Purchases',
                style: TextStyle(color: LumoraTokens.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
