import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../looks/look_widgets.dart';

/// Three pages, each showing one thing the camera does on the same picture.
class LumoraIntroView extends StatefulWidget {
  const LumoraIntroView({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<LumoraIntroView> createState() => _LumoraIntroViewState();
}

class _LumoraIntroViewState extends State<LumoraIntroView>
    with SingleTickerProviderStateMixin {
  static const _pages = [
    ('See the look first', 'Pick a look and watch it live, before you shoot.'),
    (
      'Blur the background',
      'Tap your subject. Everything around it melts away.',
    ),
    (
      'Video in any frame',
      'Record sharp video and frame it for where it goes.',
    ),
  ];

  final PageController _controller = PageController();
  late final AnimationController _demo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  int _page = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _demo.value = 0.6;
    } else if (!_demo.isAnimating) {
      _demo.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _demo.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _pages.length - 1) {
      widget.onDone();
      return;
    }
    _controller.nextPage(
      duration: LumoraMotion.slow,
      curve: LumoraMotion.enter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 12, 6),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'LUMORA',
                        style: LumoraText.title.copyWith(
                          color: LumoraColors.onPaper,
                        ),
                      ),
                    ),
                    if (!last)
                      LumoraPress(
                        onTap: widget.onDone,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'Skip',
                            style: LumoraText.label.copyWith(
                              color: LumoraColors.onPaperMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (page) => setState(() => _page = page),
                itemBuilder: (context, i) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: RepaintBoundary(
                            child: _Demo(page: i, progress: _demo),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
                      child: Text(
                        _pages[i].$1,
                        style: LumoraText.display.copyWith(
                          color: LumoraColors.onPaper,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                      child: SizedBox(
                        height: 48,
                        child: Text(
                          _pages[i].$2,
                          style: LumoraText.body.copyWith(
                            color: LumoraColors.onPaperMuted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: Row(
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: LumoraMotion.normal,
                      curve: LumoraMotion.enter,
                      margin: const EdgeInsets.only(right: 6),
                      width: i == _page ? 26 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page
                            ? LumoraColors.rose
                            : const Color(0xFFE6D8DB),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  const Spacer(),
                  AnimatedSize(
                    duration: LumoraMotion.normal,
                    curve: LumoraMotion.enter,
                    child: LumoraButton(
                      label: last ? 'Get started' : 'Next',
                      onPressed: _next,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Demo extends StatelessWidget {
  const _Demo({required this.page, required this.progress});

  final int page;
  final Animation<double> progress;

  static final int _look = lumoraLutPresets.indexWhere(
    (l) => l.id == 'teal_orange',
  );

  @override
  Widget build(BuildContext context) {
    const picture = Image(
      image: ResizeImage(AssetImage(lumoraSampleImage), height: 756),
      fit: BoxFit.cover,
      alignment: Alignment(0.55, 0),
    );
    final eased = CurvedAnimation(
      parent: progress,
      curve: Curves.easeInOutCubic,
    );
    if (page == 0) {
      return AnimatedBuilder(
        animation: eased,
        builder: (context, _) => LumoraSplit(
          split: 0.12 + 0.76 * eased.value,
          before: LookFilter(index: _look, child: picture),
          after: picture,
        ),
      );
    }
    if (page == 1) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // Blurred once and kept; only its opacity moves.
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: 9,
              sigmaY: 9,
              tileMode: TileMode.clamp,
            ),
            child: picture,
          ),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const RadialGradient(
              center: Alignment(0.1, -0.15),
              radius: 0.75,
              colors: [Colors.white, Colors.white, Color(0x00FFFFFF)],
              stops: [0, 0.5, 1],
            ).createShader(bounds),
            child: picture,
          ),
          FadeTransition(opacity: ReverseAnimation(eased), child: picture),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        picture,
        CustomPaint(painter: _FramePainter(eased)),
      ],
    );
  }
}

/// Morphs a bright frame from tall to square to wide.
class _FramePainter extends CustomPainter {
  _FramePainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final sizes = [
      Size(size.width * 0.46, size.width * 0.82),
      Size.square(size.width * 0.7),
      Size(size.width * 0.86, size.width * 0.484),
    ];
    final t = progress.value * 2;
    final frame = t < 1
        ? Size.lerp(sizes[0], sizes[1], t)!
        : Size.lerp(sizes[1], sizes[2], t - 1)!;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: frame.width,
        height: frame.height,
      ),
      const Radius.circular(18),
    );
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(rect),
        Paint()..color = const Color(0x99000000),
      )
      ..drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.progress != progress;
}
