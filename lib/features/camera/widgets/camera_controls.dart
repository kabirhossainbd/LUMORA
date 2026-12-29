import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/components/lumora_components.dart';
import '../../../core/design/lumora_icons.dart';
import '../../../core/design/lumora_tokens.dart';

/// A round control that floats on the live picture.
class CameraRoundButton extends StatelessWidget {
  const CameraRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  /// Short text shown in place of the icon.
  final String? badge;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    label: label,
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: AnimatedContainer(
        duration: LumoraMotion.normal,
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: active ? Colors.white : LumoraColors.veil,
          shape: BoxShape.circle,
        ),
        child: AnimatedSwitcher(
          duration: LumoraMotion.normal,
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: badge == null
              ? Icon(
                  icon,
                  key: ValueKey(icon),
                  size: 21,
                  color: active ? LumoraColors.onPaper : Colors.white,
                )
              : Text(
                  badge!,
                  key: ValueKey(badge),
                  style: LumoraText.number.copyWith(
                    fontSize: 12,
                    letterSpacing: -0.3,
                    color: active ? LumoraColors.onPaper : Colors.white,
                  ),
                ),
        ),
      ),
    ),
  );
}

/// A labelled tool next to the shutter.
class CameraDeckButton extends StatelessWidget {
  const CameraDeckButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final LumoraDuotoneData icon;
  final String label;
  final VoidCallback? onTap;

  /// In use, shown with a dot.
  final bool active;

  @override
  Widget build(BuildContext context) => LumoraPress(
    onTap: onTap,
    child: SizedBox(
      width: 56,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              LumoraDuotoneIcon(icon, size: 28, color: Colors.white),
              Positioned(
                right: -5,
                top: -2,
                child: AnimatedScale(
                  scale: active ? 1 : 0,
                  duration: LumoraMotion.normal,
                  curve: LumoraMotion.spring,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: LumoraColors.rose,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(dimension: 9),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: LumoraText.small.copyWith(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

/// The dark sheet that holds a group of camera settings.
class CameraPanel extends StatelessWidget {
  const CameraPanel({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(horizontal: 12),
    padding: padding ?? const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: LumoraColors.veilStrong,
      borderRadius: BorderRadius.circular(24),
    ),
    child: child,
  );
}

class CameraToggle {
  const CameraToggle(this.icon, this.label, this.active, this.onTap);

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
}

/// The viewfinder aids, in a panel that drops from the top.
class CameraTogglePanel extends StatelessWidget {
  const CameraTogglePanel({super.key, required this.toggles});

  final List<CameraToggle> toggles;

  @override
  Widget build(BuildContext context) => CameraPanel(
    padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
    child: LayoutBuilder(
      builder: (context, box) => Wrap(
        runSpacing: 10,
        children: [
          for (final t in toggles)
            SizedBox(
              width: box.maxWidth / 4,
              child: Semantics(
                toggled: t.active,
                child: LumoraPress(
                  onTap: t.onTap,
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: LumoraMotion.normal,
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: t.active ? Colors.white : LumoraColors.inkHigh,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          t.icon,
                          size: 23,
                          color: t.active ? LumoraColors.rose : Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.label,
                        maxLines: 1,
                        style: LumoraText.small.copyWith(color: Colors.white),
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

/// Zoom steps. The active one shows the exact zoom and opens the fine dial.
class CameraZoomBar extends StatelessWidget {
  const CameraZoomBar({
    super.key,
    required this.stops,
    required this.zoom,
    required this.onZoom,
    required this.onFine,
  });

  final List<double> stops;
  final ValueNotifier<double> zoom;
  final ValueChanged<double> onZoom;
  final VoidCallback onFine;

  static String _text(double z) =>
      z == z.roundToDouble() ? '${z.round()}' : z.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: zoom,
    builder: (context, current, _) {
      final active = stops.lastWhere(
        (z) => current >= z - 0.05,
        orElse: () => stops.first,
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final z in stops)
            LumoraPress(
              onTap: () => z == active ? onFine() : onZoom(z),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: AnimatedContainer(
                  duration: LumoraMotion.normal,
                  curve: LumoraMotion.spring,
                  width: z == active ? 46 : 34,
                  height: z == active ? 46 : 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: z == active
                        ? const Color(0x99000000)
                        : LumoraColors.veil,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    z == active
                        ? '${_text(double.parse(current.toStringAsFixed(1)))}×'
                        : _text(z),
                    style: LumoraText.number.copyWith(
                      fontSize: z == active ? 13 : 12,
                      color: z == active ? LumoraColors.peach : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Time and sound level while recording.
class CameraRecordingPill extends StatelessWidget {
  const CameraRecordingPill({
    super.key,
    required this.seconds,
    required this.paused,
    required this.spec,
    this.trailing,
  });

  final ValueNotifier<int> seconds;
  final bool paused;
  final String spec;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: LumoraMotion.normal,
    height: 42,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: paused ? LumoraColors.veilStrong : LumoraColors.recording,
      borderRadius: BorderRadius.circular(21),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder(
          valueListenable: seconds,
          builder: (context, s, _) => Text(
            '${(s ~/ 60).toString().padLeft(2, '0')}:'
            '${(s % 60).toString().padLeft(2, '0')}',
            style: LumoraText.number.copyWith(
              fontSize: 16,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          paused ? 'Paused' : spec,
          style: LumoraText.small.copyWith(color: Colors.white),
        ),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    ),
  );
}

/// An aperture that opens and closes while the camera starts.
class CameraStarting extends StatefulWidget {
  const CameraStarting({super.key});

  @override
  State<CameraStarting> createState() => _CameraStartingState();
}

class _CameraStartingState extends State<CameraStarting>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      label: 'Starting the camera',
      child: CustomPaint(
        size: const Size.square(72),
        painter: _AperturePainter(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic),
        ),
      ),
    ),
  );
}

class _AperturePainter extends CustomPainter {
  _AperturePainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    const blades = 6;
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final hole = radius * (0.22 + 0.5 * progress.value);
    final turn = progress.value * math.pi / 5;
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius - 1.2, line);
    for (var i = 0; i < blades; i++) {
      final angle = turn + i * 2 * math.pi / blades;
      final inner = center + Offset.fromDirection(angle, hole);
      // Each blade runs from a corner of the hole to the rim.
      final direction = Offset.fromDirection(angle + math.pi * 2 / 3);
      final b =
          (inner - center).dx * direction.dx +
          (inner - center).dy * direction.dy;
      final reach =
          -b + math.sqrt(b * b - hole * hole + (radius - 1.2) * (radius - 1.2));
      canvas.drawLine(inner, inner + direction * reach, line);
    }
  }

  @override
  bool shouldRepaint(_AperturePainter old) => false;
}
