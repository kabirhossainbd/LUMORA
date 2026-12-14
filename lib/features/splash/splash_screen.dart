import 'package:flutter/material.dart';

import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';

class LumoraSplashView extends StatefulWidget {
  const LumoraSplashView({
    super.key,
    required this.onEnterCamera,
  });

  final VoidCallback onEnterCamera;

  @override
  State<LumoraSplashView> createState() => _LumoraSplashViewState();
}

class _LumoraSplashViewState extends State<LumoraSplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..forward();

  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const highlights = [
      ('Manual Pro Wheel', 'Live ISO, Shutter, WB & Focus'),
      ('C++17 Color & LUTs', 'Real-time 3D .cube & non-destructive edits'),
      ('Cinematic Video & RAW', 'Hardware-encoded MP4 & DNG capture'),
    ];

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.35),
          radius: 1.1,
          colors: [
            Color(0xFF151A24),
            LumoraTokens.obsidianBlack,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(LumoraTokens.xl),
        child: FadeTransition(
          opacity: _fade,
          child: Column(
            children: [
              const Spacer(),
              ScaleTransition(
                scale: _scale,
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LumoraTokens.goldGradient,
                    boxShadow: [
                      BoxShadow(
                        color: LumoraTokens.champagneGold.withValues(
                          alpha: 0.25,
                        ),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.camera_outlined,
                    color: LumoraTokens.obsidianBlack,
                    size: 44,
                  ),
                ),
              ),
              const SizedBox(height: LumoraTokens.xl),
              const Text(
                'LUMORA',
                style: LumoraTokens.brandLogo,
              ),
              const SizedBox(height: LumoraTokens.xs),
              const Text(
                'CAPTURE. CREATE. INSPIRE.',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 2.2,
                  color: LumoraTokens.secondaryText,
                ),
              ),
              const SizedBox(height: LumoraTokens.xl),
              LumoraCard(
                child: Column(
                  children: [
                    for (final item in highlights)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              color: LumoraTokens.primaryAccent,
                              size: 18,
                            ),
                            const SizedBox(width: LumoraTokens.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$1,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: LumoraTokens.primaryText,
                                    ),
                                  ),
                                  Text(
                                    item.$2,
                                    style: LumoraTokens.caption,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: LumoraButton(
                  label: 'Start Capturing',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: widget.onEnterCamera,
                ),
              ),
              const SizedBox(height: LumoraTokens.md),
              const Text(
                '100% On-Device Processing • Privacy First',
                style: LumoraTokens.caption,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
