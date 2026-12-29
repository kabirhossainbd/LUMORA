import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';
import '../camera/camera_mode.dart';
import '../gallery/session_media.dart';
import '../looks/look_widgets.dart';

class LumoraHomeDashboard extends StatelessWidget {
  const LumoraHomeDashboard({
    super.key,
    required this.isPro,
    required this.media,
    required this.onOpenCamera,
    required this.onOpenMode,
    required this.onOpenLook,
    required this.onOpenMedia,
    required this.onOpenGallery,
    required this.onOpenLooks,
    required this.onOpenSettings,
    required this.onOpenPremium,
  });

  final bool isPro;
  final List<SessionMediaItem> media;
  final VoidCallback onOpenCamera;
  final ValueChanged<LumoraCameraMode> onOpenMode;
  final ValueChanged<int> onOpenLook;
  final ValueChanged<SessionMediaItem> onOpenMedia;
  final VoidCallback onOpenGallery;
  final VoidCallback onOpenLooks;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenPremium;

  static const _modes = [
    LumoraCameraMode.portrait,
    LumoraCameraMode.video,
    LumoraCameraMode.night,
    LumoraCameraMode.slowMo,
    LumoraCameraMode.pro,
  ];

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 150),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'LUMORA',
                            style: LumoraText.display.copyWith(
                              fontSize: 26,
                              letterSpacing: 1,
                              color: LumoraColors.onPaper,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      LumoraPress(
                        onTap: onOpenPremium,
                        label: 'LUMORA Pro',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: LumoraColors.blush,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            isPro ? 'Pro' : 'Get Pro',
                            style: LumoraText.label.copyWith(
                              color: const Color(0xFFB81E48),
                            ),
                          ),
                        ),
                      ),
                      LumoraPress(
                        onTap: onOpenSettings,
                        label: 'Settings',
                        child: const SizedBox.square(
                          dimension: 48,
                          child: Icon(
                            LumoraIcons.gearSix,
                            color: LumoraColors.onPaper,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                LumoraReveal(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: (size.height * 0.43).clamp(260.0, 440.0),
                      child: _LookStage(onTry: onOpenLook),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                LumoraReveal(
                  index: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        for (final mode in _modes)
                          Expanded(
                            child: _ModeShortcut(
                              mode: mode,
                              onTap: () => onOpenMode(mode),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                LumoraReveal(
                  index: 2,
                  child: _Recent(
                    media: media,
                    onOpen: onOpenMedia,
                    onOpenAll: onOpenGallery,
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _Dock(
              onGallery: onOpenGallery,
              onCamera: onOpenCamera,
              onLooks: onOpenLooks,
            ),
          ),
        ],
      ),
    );
  }
}

/// A photo that keeps changing its look with a moving line, so the looks sell themselves.
class _LookStage extends StatefulWidget {
  const _LookStage({required this.onTry});

  final ValueChanged<int> onTry;

  @override
  State<_LookStage> createState() => _LookStageState();
}

class _LookStageState extends State<_LookStage>
    with SingleTickerProviderStateMixin {
  static const _looks = [
    'peach',
    'teal_orange',
    'cloud',
    'vintage',
    'rosy',
    'noir_bw',
  ];
  static final _indexes = [
    for (final id in _looks) lumoraLutPresets.indexWhere((l) => l.id == id),
  ];

  late final AnimationController _wipe =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3600),
      )..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        setState(() => _step++);
        _wipe.forward(from: 0);
      });

  /// The line crosses in the first part, then the new look rests.
  late final Animation<double> _line = CurvedAnimation(
    parent: _wipe,
    curve: const Interval(0, 0.42, curve: Curves.easeInOutCubic),
  );
  int _step = 0;

  int _look(int step) => _indexes[step % _indexes.length];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode is off while another page covers this one.
    if (MediaQuery.disableAnimationsOf(context)) {
      _wipe.value = 0.5;
    } else if (!_wipe.isAnimating) {
      _wipe.forward();
    }
  }

  @override
  void dispose() {
    _wipe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const picture = Image(
      image: ResizeImage(AssetImage(lumoraSampleImage), height: 756),
      fit: BoxFit.cover,
      alignment: Alignment(0.55, 0),
    );
    final previous = LookFilter(
      index: _step == 0 ? 0 : _look(_step - 1),
      child: picture,
    );
    final next = LookFilter(index: _look(_step), child: picture);
    return LumoraPress(
      scale: 0.98,
      onTap: () => widget.onTry(_look(_step)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _line,
                builder: (context, _) => LumoraSplit(
                  split: _line.value,
                  before: next,
                  after: previous,
                  handle: false,
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.center,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xA6000000)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 16, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: LumoraMotion.slow,
                      // The old name is gone before the new one arrives.
                      switchInCurve: const Interval(
                        0.4,
                        1,
                        curve: LumoraMotion.enter,
                      ),
                      switchOutCurve: const Interval(0.6, 1),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.bottomLeft,
                        children: [...previous, ?current],
                      ),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.4),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: FittedBox(
                        key: ValueKey(_step),
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          lumoraLutPresets[_look(_step)].name,
                          style: LumoraText.display.copyWith(
                            fontSize: 34,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    height: 44,
                    margin: const EdgeInsets.only(left: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Try it',
                      style: LumoraText.label.copyWith(
                        fontSize: 14,
                        color: LumoraColors.onPaper,
                      ),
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

class _ModeShortcut extends StatelessWidget {
  const _ModeShortcut({required this.mode, required this.onTap});

  final LumoraCameraMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    child: Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: LumoraColors.card,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14703048),
                blurRadius: 14,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: LumoraDuotoneIcon(
            mode.icon,
            color: LumoraColors.rose,
            size: 25,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          mode.label,
          maxLines: 1,
          style: LumoraText.small.copyWith(
            fontSize: 12.5,
            color: LumoraColors.onPaper,
          ),
        ),
      ],
    ),
  );
}

class _Recent extends StatelessWidget {
  const _Recent({
    required this.media,
    required this.onOpen,
    required this.onOpenAll,
  });

  final List<SessionMediaItem> media;
  final ValueChanged<SessionMediaItem> onOpen;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Recent',
                style: LumoraText.title.copyWith(color: LumoraColors.onPaper),
              ),
            ),
            if (media.isNotEmpty)
              LumoraPress(
                onTap: onOpenAll,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    'See all',
                    style: LumoraText.label.copyWith(
                      color: const Color(0xFFB81E48),
                    ),
                  ),
                ),
              )
            else
              const SizedBox(height: 38),
          ],
        ),
      ),
      if (media.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Nothing yet. Tap the button below and take your first photo.',
            style: LumoraText.body.copyWith(color: LumoraColors.onPaperMuted),
          ),
        )
      else
        SizedBox(
          height: 124,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: media.length.clamp(0, 12),
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => LumoraPress(
              onTap: () => onOpen(media[i]),
              child: SizedBox(
                width: 96,
                child: MediaThumb(item: media[i], radius: 20),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.onGallery,
    required this.onCamera,
    required this.onLooks,
  });

  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onLooks;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, bottom + 14),
      child: SizedBox(
        height: 92,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 66,
              decoration: BoxDecoration(
                color: LumoraColors.card,
                borderRadius: BorderRadius.circular(33),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x29502036),
                    blurRadius: 28,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _DockItem(
                      icon: LumoraDuotone.images,
                      label: 'Gallery',
                      onTap: onGallery,
                    ),
                  ),
                  const SizedBox(width: 96),
                  Expanded(
                    child: _DockItem(
                      icon: LumoraDuotone.sparkle,
                      label: 'Looks',
                      onTap: onLooks,
                    ),
                  ),
                ],
              ),
            ),
            LumoraPress(
              onTap: onCamera,
              label: 'Open Camera',
              child: Container(
                width: 88,
                height: 88,
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: LumoraColors.card,
                  shape: BoxShape.circle,
                ),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LumoraColors.brand,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    LumoraIcons.cameraFill,
                    color: Colors.white,
                    size: 34,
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

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final LumoraDuotoneData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        LumoraDuotoneIcon(icon, size: 23, color: LumoraColors.onPaper),
        const SizedBox(height: 3),
        Text(
          label,
          style: LumoraText.small.copyWith(color: LumoraColors.onPaper),
        ),
      ],
    ),
  );
}
