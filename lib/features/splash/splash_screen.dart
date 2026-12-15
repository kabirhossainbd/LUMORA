import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  final PageController _pageController = PageController();
  int _currentPage = 0;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  )..forward();

  late final Animation<double> _heroFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.70, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _logoProgress = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.80, curve: Curves.easeOutQuart),
  );

  late final Animation<double> _ctaFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.40, 1.0, curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _pageController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleEnter() {
    HapticFeedback.lightImpact();
    widget.onEnterCamera();
  }

  void _handlePrimaryButton() {
    if (_currentPage < 2) {
      HapticFeedback.selectionClick();
      _pageController.nextPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    } else {
      _handleEnter();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == 2;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Dark cinematic lens studio background
        Image.asset(
          'assets/images/intro_lens_bg.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            color: LumoraTokens.deepBlack,
          ),
        ),
        // Cinematic radial + vertical atmospheric gradient scrim
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x66050609),
                Color(0x55050609),
                Color(0xD8050609),
                Color(0xFC050609),
              ],
              stops: [0.0, 0.34, 0.64, 1.0],
            ),
          ),
        ),
        // Subtle warm champagne + violet studio glow behind hero center
        IgnorePointer(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 450),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.15),
                radius: 0.85,
                colors: [
                  (_currentPage == 1
                          ? LumoraTokens.electricViolet
                          : LumoraTokens.champagneGold)
                      .withValues(alpha: 0.12),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Top-right Skip pill
                Align(
                  alignment: Alignment.centerRight,
                  child: FadeTransition(
                    opacity: _heroFade,
                    child: GestureDetector(
                      onTap: _handleEnter,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Skip',
                              style: TextStyle(
                                fontFamily: LumoraTokens.fontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: LumoraTokens.primaryText,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: LumoraTokens.titaniumSilver,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Swipeable 3-page middle-aligned content
                Expanded(
                  child: FadeTransition(
                    opacity: _heroFade,
                    child: PageView(
                      controller: _pageController,
                      physics: const BouncingScrollPhysics(),
                      onPageChanged: (index) {
                        HapticFeedback.selectionClick();
                        setState(() => _currentPage = index);
                      },
                      children: [
                        // Page 1: LUMORA Cinematic Brand Hero
                        AnimatedBuilder(
                          animation: _logoProgress,
                          builder: (context, _) => _IntroSlidePage(
                            heroIcon: RepaintBoundary(
                              child: SizedBox(
                                width: 92,
                                height: 92,
                                child: CustomPaint(
                                  painter: _GoldApertureMarkPainter(
                                    progress: _logoProgress.value,
                                  ),
                                ),
                              ),
                            ),
                            wordmark: const _LumoraBrandLogoMark(),
                            tagline: 'Capture. Create. Inspire.',
                            tiles: const [
                              _IntroFeatureTile(
                                iconWidget: Icon(
                                  Icons.photo_camera_outlined,
                                  color: LumoraTokens.champagneGold,
                                  size: 25,
                                ),
                                title: 'Pro Camera',
                                subtitle: 'Manual Control',
                              ),
                              _IntroFeatureTile(
                                iconWidget: Icon(
                                  Icons.auto_fix_high_outlined,
                                  color: LumoraTokens.champagneGold,
                                  size: 25,
                                ),
                                title: 'Powerful Editor',
                                subtitle: 'Edit Like Pro',
                              ),
                              _IntroFeatureTile(
                                iconWidget: _FourKBadge(),
                                title: '4K Video',
                                subtitle: 'Ultra HD Quality',
                              ),
                            ],
                          ),
                        ),
                        // Page 2: Precision Pro Wheel
                        _IntroSlidePage(
                          heroIcon: RepaintBoundary(
                            child: SizedBox(
                              width: 92,
                              height: 92,
                              child: CustomPaint(
                                painter: _ProDialHeroPainter(),
                              ),
                            ),
                          ),
                          wordmark: const _CinematicWordmark(
                            leading: 'PRO WHEE',
                            accent: 'L',
                            fontSize: 28,
                            letterSpacing: 4.4,
                          ),
                          tagline: 'Precision Manual Controls.',
                          tiles: const [
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.iso_rounded,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: 'ISO & Shutter',
                              subtitle: 'Live Pro Dial',
                            ),
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.wb_sunny_outlined,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: 'White Balance',
                              subtitle: 'Kelvin Control',
                            ),
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.center_focus_strong_outlined,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: 'Manual Focus',
                              subtitle: 'Sharp Accuracy',
                            ),
                          ],
                        ),
                        // Page 3: Cinematic Color & RAW
                        _IntroSlidePage(
                          heroIcon: RepaintBoundary(
                            child: SizedBox(
                              width: 92,
                              height: 92,
                              child: CustomPaint(
                                painter: _CinemaPrismHeroPainter(),
                              ),
                            ),
                          ),
                          wordmark: const _CinematicWordmark(
                            leading: 'CINEMA LU',
                            accent: 'T',
                            fontSize: 28,
                            letterSpacing: 4.4,
                          ),
                          tagline: 'Real-Time 3D Color Grading.',
                          tiles: const [
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.palette_outlined,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: '3D .CUBE LUTs',
                              subtitle: 'GPU Accelerated',
                            ),
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.raw_on_outlined,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: 'RAW + DNG',
                              subtitle: 'Full Latitude',
                            ),
                            _IntroFeatureTile(
                              iconWidget: Icon(
                                Icons.shield_outlined,
                                color: LumoraTokens.champagneGold,
                                size: 25,
                              ),
                              title: '100% Offline',
                              subtitle: 'Privacy First',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Centered 3 Pagination Dots
                FadeTransition(
                  opacity: _ctaFade,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        _Dot(active: _currentPage == i),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                // Centered Gold Gradient "Next >" -> "Get Started >" CTA
                AnimatedBuilder(
                  animation: _ctaFade,
                  builder: (context, _) {
                    final v = _ctaFade.value;
                    return Opacity(
                      opacity: v,
                      child: Transform.translate(
                        offset: Offset(0, 12 * (1 - v)),
                        child: GestureDetector(
                          onTap: _handlePrimaryButton,
                          child: Container(
                            width: double.infinity,
                            height: 52,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFFF6E7BE),
                                  LumoraTokens.champagneGold,
                                  Color(0xFF9F7A3E),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(28),
                              boxShadow: [
                                BoxShadow(
                                  color: LumoraTokens.champagneGold
                                      .withValues(alpha: 0.28),
                                  blurRadius: 20,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: Row(
                                key: ValueKey(isLastPage),
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    isLastPage ? 'Get Started' : 'Next',
                                    style: const TextStyle(
                                      fontFamily: LumoraTokens.fontFamily,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                      color: LumoraTokens.obsidianBlack,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 21,
                                    color: LumoraTokens.obsidianBlack,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Exact LUMORA logo lockup: Montserrat ExtraBold (800) pure white "LUMOR"
/// paired with a custom-drawn beveled metallic gold chevron "A".
class _LumoraBrandLogoMark extends StatelessWidget {
  const _LumoraBrandLogoMark();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Text(
          'LUMOR',
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: 2.6,
            color: LumoraTokens.pureWhite,
            height: 1.0,
          ),
        ),
        const SizedBox(width: 2),
        SizedBox(
          width: 26,
          height: 25,
          child: CustomPaint(
            painter: _CustomGoldAPainter(),
          ),
        ),
      ],
    );
  }
}

class _CustomGoldAPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeW = w * 0.21;

    // Outer chevron A legs (no horizontal crossbar, matching reference)
    final path = Path()
      ..moveTo(0, h)
      ..lineTo(w * 0.44, 0)
      ..lineTo(w * 0.56, 0)
      ..lineTo(w, h)
      ..lineTo(w - strokeW * 1.05, h)
      ..lineTo(w * 0.50, h * 0.23)
      ..lineTo(strokeW * 1.05, h)
      ..close();

    final rect = Offset.zero & size;
    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFE8D3A1),
          Color(0xFFD6B779),
          Color(0xFFA9874E),
        ],
      ).createShader(rect);

    canvas.drawPath(path, fillPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Sleek metallic cinematic wordmark with silver-white body & gold-gradient accent letter.
class _CinematicWordmark extends StatelessWidget {
  const _CinematicWordmark({
    required this.leading,
    required this.accent,
    required this.fontSize,
    required this.letterSpacing,
  });

  final String leading;
  final String accent;
  final double fontSize;
  final double letterSpacing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFFFFFFF),
              Color(0xFFD8DCE5),
              Color(0xFF9AA3B5),
            ],
          ).createShader(bounds),
          child: Text(
            leading,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.6,
              color: Colors.white,
              height: 1.0,
            ),
          ),
        ),
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFE8D3A1),
              LumoraTokens.champagneGold,
              Color(0xFFA9874E),
            ],
          ).createShader(bounds),
          child: Text(
            accent,
            style: TextStyle(
              fontFamily: 'Montserrat',
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.6,
              color: Colors.white,
              height: 1.0,
            ),
          ),
        ),
      ],
    );
  }
}

class _IntroSlidePage extends StatelessWidget {
  const _IntroSlidePage({
    required this.heroIcon,
    required this.wordmark,
    required this.tagline,
    required this.tiles,
  });

  final Widget heroIcon;
  final Widget wordmark;
  final String tagline;
  final List<_IntroFeatureTile> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Spacer(flex: 3),
        heroIcon,
        const SizedBox(height: 18),
        wordmark,
        const SizedBox(height: 10),
        Text(
          tagline,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: LumoraTokens.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            letterSpacing: 1.0,
            color: Color(0xFFB8BFC9),
          ),
        ),
        const Spacer(flex: 2),
        Row(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: tiles[i]),
            ],
          ],
        ),
      ],
    );
  }
}

class _IntroFeatureTile extends StatelessWidget {
  const _IntroFeatureTile({
    required this.iconWidget,
    required this.title,
    required this.subtitle,
  });

  final Widget iconWidget;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xD9151923),
            const Color(0xD90A0C11),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.11),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 28, child: Center(child: iconWidget)),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: LumoraTokens.pureWhite,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontSize: 10,
              fontWeight: FontWeight.w400,
              color: LumoraTokens.mutedGrey,
            ),
          ),
        ],
      ),
    );
  }
}

class _FourKBadge extends StatelessWidget {
  const _FourKBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: LumoraTokens.champagneGold,
          width: 1.5,
        ),
      ),
      child: const Text(
        '4K',
        style: TextStyle(
          fontFamily: LumoraTokens.fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: LumoraTokens.champagneGold,
          height: 1.1,
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: active ? 20 : 6,
      height: 6,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        color: active
            ? LumoraTokens.champagneGold
            : Colors.white.withValues(alpha: 0.22),
      ),
    );
  }
}

/// Slide 1 Hero: Metallic Champagne Gold 6-blade Aperture with optical glow.
class _GoldApertureMarkPainter extends CustomPainter {
  _GoldApertureMarkPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.42;
    final innerR = outerR * (0.34 + 0.08 * progress);
    final spin = (1.0 - progress) * -0.9;

    // Subtle halo
    canvas.drawCircle(
      center,
      size.width * 0.50,
      Paint()
        ..shader = RadialGradient(
          colors: [
            LumoraTokens.champagneGold.withValues(alpha: 0.22 * progress),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: size.width * 0.50)),
    );

    // Outer thin metallic ring
    canvas.drawCircle(
      center,
      outerR + 4,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = LumoraTokens.champagneGold.withValues(alpha: 0.35),
    );

    final shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFFF6E7BE),
        LumoraTokens.champagneGold,
        Color(0xFF987338),
      ],
    ).createShader(Rect.fromCircle(center: center, radius: outerR));

    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: outerR)),
    );

    const blades = 6;
    const step = (2 * math.pi) / blades;
    for (var i = 0; i < blades; i++) {
      final a1 = spin + i * step;
      final a2 = a1 + step * 0.78;
      final aInner1 = a1 + 0.58;
      final aInner2 = a1 + step * 0.78 + 0.36;

      final p1 = Offset(
        center.dx + math.cos(a1) * outerR * 1.05,
        center.dy + math.sin(a1) * outerR * 1.05,
      );
      final p2 = Offset(
        center.dx + math.cos(a2) * outerR * 1.05,
        center.dy + math.sin(a2) * outerR * 1.05,
      );
      final p3 = Offset(
        center.dx + math.cos(aInner2) * innerR,
        center.dy + math.sin(aInner2) * innerR,
      );
      final p4 = Offset(
        center.dx + math.cos(aInner1) * innerR,
        center.dy + math.sin(aInner1) * innerR,
      );

      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy)
        ..lineTo(p4.dx, p4.dy)
        ..close();

      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoldApertureMarkPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Slide 2 Hero: Precision Cinema Dial with knurled ring & glowing gold needle.
class _ProDialHeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.43;

    // Atmospheric violet + gold glow
    canvas.drawCircle(
      center,
      size.width * 0.50,
      Paint()
        ..shader = RadialGradient(
          colors: [
            LumoraTokens.electricViolet.withValues(alpha: 0.24),
            LumoraTokens.champagneGold.withValues(alpha: 0.10),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: size.width * 0.50)),
    );

    // Outer metallic ring
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..shader = const SweepGradient(
          colors: [
            Color(0xFF3E4556),
            LumoraTokens.champagneGold,
            Color(0xFF282D3A),
            LumoraTokens.electricViolet,
            Color(0xFF3E4556),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: outerR)),
    );

    // Precision tick marks around dial
    const ticks = 24;
    for (var i = 0; i < ticks; i++) {
      final a = -math.pi * 0.85 + (i / (ticks - 1)) * math.pi * 1.7;
      final isMajor = i % 4 == 0;
      final r1 = outerR * (isMajor ? 0.72 : 0.78);
      final r2 = outerR * 0.88;
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * r1, center.dy + math.sin(a) * r1),
        Offset(center.dx + math.cos(a) * r2, center.dy + math.sin(a) * r2),
        Paint()
          ..color = isMajor
              ? LumoraTokens.champagneGold
              : LumoraTokens.titaniumSilver.withValues(alpha: 0.45)
          ..strokeWidth = isMajor ? 1.8 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Inner dark glass core & gold pointer needle
    canvas.drawCircle(
      center,
      outerR * 0.52,
      Paint()..color = const Color(0xFF0D1119),
    );
    const needleAngle = -math.pi * 0.32;
    canvas.drawLine(
      center,
      Offset(
        center.dx + math.cos(needleAngle) * (outerR * 0.62),
        center.dy + math.sin(needleAngle) * (outerR * 0.62),
      ),
      Paint()
        ..color = LumoraTokens.champagneGold
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      center,
      4.5,
      Paint()..color = LumoraTokens.champagneGold,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Slide 3 Hero: Cinema Anamorphic Frame & 3D LUT Color Prism.
class _CinemaPrismHeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Warm gold + cyan/violet optical glow
    canvas.drawCircle(
      center,
      size.width * 0.50,
      Paint()
        ..shader = RadialGradient(
          colors: [
            LumoraTokens.champagneGold.withValues(alpha: 0.22),
            LumoraTokens.electricViolet.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: size.width * 0.50)),
    );

    // Outer cinema 16:9 frame
    final frameRect = Rect.fromCenter(
      center: center,
      width: size.width * 0.74,
      height: size.height * 0.52,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(12)),
      Paint()..color = const Color(0xCC0D1017),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(12)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF6E7BE),
            LumoraTokens.champagneGold,
            LumoraTokens.electricViolet,
          ],
        ).createShader(frameRect),
    );

    // 3 interlocking LUT color-grading circles inside frame
    final r = size.width * 0.125;
    final colors = [
      LumoraTokens.champagneGold.withValues(alpha: 0.85),
      const Color(0xFF4CC9F0).withValues(alpha: 0.72),
      LumoraTokens.electricViolet.withValues(alpha: 0.82),
    ];
    final offsets = [
      Offset(center.dx - r * 0.65, center.dy + r * 0.28),
      Offset(center.dx + r * 0.65, center.dy + r * 0.28),
      Offset(center.dx, center.dy - r * 0.55),
    ];
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        offsets[i],
        r,
        Paint()..color = colors[i],
      );
      canvas.drawCircle(
        offsets[i],
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
