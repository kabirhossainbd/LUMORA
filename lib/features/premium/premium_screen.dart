import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/lut_presets.dart';
import '../../commercial/entitlement_service.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../looks/look_widgets.dart';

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
  late bool _isPro = widget.entitlements.currentTier == LumoraTier.proStudio;

  static const _strips = ['rosy', 'teal_orange', 'golden', 'noir_bw'];

  static const _features = [
    (LumoraIcons.sparkle, 'Every look, live in the camera'),
    (LumoraIcons.slidersHorizontal, 'Look strength from subtle to full'),
    (LumoraIcons.filmStrip, 'Looks recorded straight into video'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('LUMORA Pro')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // One picture in four looks, each showing its own strip.
                    for (final (i, id) in _strips.indexed)
                      LumoraReveal(
                        index: i * 2,
                        child: ClipRect(
                          clipper: _StripClipper(i, _strips.length),
                          child: LookFilter(
                            index: lumoraLutPresets.indexWhere(
                              (l) => l.id == id,
                            ),
                            child: const Image(
                              image: ResizeImage(
                                AssetImage(lumoraSampleImage),
                                height: 756,
                              ),
                              fit: BoxFit.cover,
                              alignment: Alignment(0.55, 0),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'One picture,\nmany moods',
                style: LumoraText.display.copyWith(color: LumoraColors.onPaper),
              ),
            ),
            const SizedBox(height: 14),
            for (final (icon, text) in _features)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    Icon(icon, color: LumoraColors.rose, size: 22),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        text,
                        style: LumoraText.body.copyWith(
                          color: LumoraColors.onPaper,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: LumoraButton(
                label: _isPro ? 'Turn Pro off' : 'Turn Pro on',
                tonal: _isPro,
                onPressed: () {
                  setState(() => _isPro = !_isPro);
                  widget.onTierChanged(
                    _isPro ? LumoraTier.proStudio : LumoraTier.free,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StripClipper extends CustomClipper<Rect> {
  const _StripClipper(this.index, this.count);

  final int index;
  final int count;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    size.width * index / count,
    0,
    size.width / count,
    size.height,
  );

  @override
  bool shouldReclip(_StripClipper old) => false;
}
