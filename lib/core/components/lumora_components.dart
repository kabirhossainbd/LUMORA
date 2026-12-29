import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/lumora_icons.dart';
import '../design/lumora_tokens.dart';

/// Shrinks a little under the finger and springs back. The base of every tappable thing.
class LumoraPress extends StatefulWidget {
  const LumoraPress({
    super.key,
    required this.child,
    required this.onTap,
    this.label,
    this.scale = 0.92,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Read by screen readers and shown on a long press.
  final String? label;
  final double scale;

  @override
  State<LumoraPress> createState() => _LumoraPressState();
}

class _LumoraPressState extends State<LumoraPress> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final button = Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: _down ? LumoraMotion.quick : LumoraMotion.normal,
          curve: _down ? Curves.easeOut : LumoraMotion.spring,
          child: widget.child,
        ),
      ),
    );
    final label = widget.label;
    return label == null ? button : Tooltip(message: label, child: button);
  }
}

/// Fades and lifts its child into place once. [index] staggers neighbours.
class LumoraReveal extends StatefulWidget {
  const LumoraReveal({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  State<LumoraReveal> createState() => _LumoraRevealState();
}

class _LumoraRevealState extends State<LumoraReveal>
    with SingleTickerProviderStateMixin {
  late final int _delay = 60 * widget.index.clamp(0, 8);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LumoraMotion.slow + Duration(milliseconds: _delay),
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      _delay / _controller.duration!.inMilliseconds,
      1,
      curve: LumoraMotion.enter,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _progress,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.12),
        end: Offset.zero,
      ).animate(_progress),
      child: widget.child,
    ),
  );
}

class LumoraButton extends StatelessWidget {
  const LumoraButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.tonal = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  /// A quieter look for the second choice.
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = tonal
        ? (dark ? LumoraColors.inkHigh : LumoraColors.blush)
        : LumoraColors.rose;
    final foreground = tonal && !dark ? const Color(0xFFB81E48) : Colors.white;
    return LumoraPress(
      onTap: busy ? null : onPressed,
      scale: 0.96,
      child: AnimatedOpacity(
        duration: LumoraMotion.quick,
        opacity: onPressed == null ? 0.45 : 1,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: foreground,
                  ),
                )
              else if (icon != null)
                Icon(icon, size: 20, color: foreground),
              if (busy || icon != null) const SizedBox(width: 10),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LumoraText.label.copyWith(
                    fontSize: 15,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One choice out of a few, with a thumb that glides to it.
class LumoraSegments<T> extends StatelessWidget {
  const LumoraSegments({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.disabled = const {},
  });

  final Map<T, String> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final Set<T> disabled;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final index = items.keys.toList().indexOf(selected);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: dark ? const Color(0x1FFFFFFF) : LumoraColors.line,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          if (index >= 0)
            AnimatedAlign(
              duration: LumoraMotion.normal,
              curve: LumoraMotion.enter,
              alignment: Alignment(
                items.length == 1 ? 0 : -1 + 2 * index / (items.length - 1),
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: 1 / items.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final entry in items.entries)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: entry.key == selected,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: disabled.contains(entry.key)
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              onChanged(entry.key);
                            },
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: LumoraMotion.normal,
                          style: LumoraText.label.copyWith(
                            color: entry.key == selected
                                ? LumoraColors.onPaper
                                : (dark
                                          ? Colors.white
                                          : LumoraColors.onPaperMuted)
                                      .withValues(
                                        alpha: disabled.contains(entry.key)
                                            ? 0.35
                                            : 1,
                                      ),
                          ),
                          child: Text(entry.value, maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A slider that can be dragged anywhere. It fills from [neutral] and ticks when it passes it;
/// a double tap goes back there.
class LumoraSlider extends StatelessWidget {
  const LumoraSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.min = 0,
    this.max = 1,
    this.neutral = 0,
    this.format,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final String label;
  final double min;
  final double max;
  final double neutral;
  final String Function(double)? format;

  String _text(double v) => format?.call(v) ?? '${(v * 100).round()}';

  void _set(double next) {
    final clamped = next.clamp(min, max);
    if (clamped == value) return;
    final passed = (value - neutral).sign != (clamped - neutral).sign;
    if (passed || clamped == min || clamped == max) {
      HapticFeedback.selectionClick();
    }
    onChanged(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final step = (max - min) / 20;
    return Semantics(
      slider: true,
      label: label,
      value: _text(value),
      increasedValue: _text((value + step).clamp(min, max)),
      decreasedValue: _text((value - step).clamp(min, max)),
      onIncrease: () => _set(value + step),
      onDecrease: () => _set(value - step),
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // The knob stays inside the track at both ends.
                final travel = box.maxWidth - 28;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) =>
                      _set(value + d.delta.dx / travel * (max - min)),
                  onTapUp: (d) => _set(
                    min + (d.localPosition.dx - 14) / travel * (max - min),
                  ),
                  onDoubleTap: () => _set(neutral),
                  child: SizedBox(
                    height: 44,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _SliderPainter(
                        at: (value - min) / (max - min),
                        neutral: (neutral - min) / (max - min),
                        track: dark
                            ? const Color(0x33FFFFFF)
                            : LumoraColors.line,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            width: 50,
            child: Text(
              _text(value),
              textAlign: TextAlign.end,
              style: LumoraText.number.copyWith(
                color: dark ? Colors.white : LumoraColors.onPaper,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.at,
    required this.neutral,
    required this.track,
  });

  final double at;
  final double neutral;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    double x(double v) => 14 + v.clamp(0.0, 1.0) * (size.width - 28);
    final line = Paint()
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawLine(Offset(x(0), y), Offset(x(1), y), line);
    if (at != neutral) {
      line.color = LumoraColors.rose;
      canvas.drawLine(Offset(x(neutral), y), Offset(x(at), y), line);
    }
    if (neutral > 0 && neutral < 1) {
      canvas.drawCircle(
        Offset(x(neutral), y),
        4,
        Paint()..color = Colors.white,
      );
    }
    final knob = Offset(x(at), y);
    canvas.drawCircle(
      knob.translate(0, 1.5),
      12,
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(knob, 12, Paint()..color = Colors.white);
    canvas.drawCircle(knob, 4.5, Paint()..color = LumoraColors.rose);
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.at != at || old.neutral != neutral || old.track != track;
}

class LumoraSwitch extends StatelessWidget {
  const LumoraSwitch({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: LumoraMotion.normal,
    curve: LumoraMotion.enter,
    width: 50,
    height: 30,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: value ? LumoraColors.rose : const Color(0xFFD9CFD2),
      borderRadius: BorderRadius.circular(15),
    ),
    child: AnimatedAlign(
      duration: LumoraMotion.normal,
      curve: LumoraMotion.spring,
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      child: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: SizedBox.square(dimension: 24),
      ),
    ),
  );
}

/// Drag the handle to compare two versions of the same picture.
class LumoraCompare extends StatefulWidget {
  const LumoraCompare({super.key, required this.before, required this.after});

  final Widget before;
  final Widget after;

  @override
  State<LumoraCompare> createState() => _LumoraCompareState();
}

class _LumoraCompareState extends State<LumoraCompare> {
  double _split = 0.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => setState(
        () => _split = (_split + d.delta.dx / box.maxWidth).clamp(0.04, 0.96),
      ),
      child: LumoraSplit(
        split: _split,
        before: widget.before,
        after: widget.after,
      ),
    ),
  );
}

/// Shows [before] on the left of [split] and [after] on the right.
class LumoraSplit extends StatelessWidget {
  const LumoraSplit({
    super.key,
    required this.split,
    required this.before,
    required this.after,
    this.handle = true,
  });

  final double split;
  final Widget before;
  final Widget after;
  final bool handle;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      after,
      ClipRect(clipper: _LeftClipper(split), child: before),
      if (split > 0.001 && split < 0.999)
        Align(
          alignment: Alignment(split * 2 - 1, 0),
          child: const SizedBox(
            width: 2,
            height: double.infinity,
            child: ColoredBox(color: Colors.white),
          ),
        ),
      if (handle)
        Align(
          alignment: Alignment(split * 2 - 1, 0.7),
          // As narrow as the line, so both move together.
          child: const SizedBox(
            width: 2,
            height: 36,
            child: OverflowBox(
              maxWidth: 36,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 36,
                  child: Icon(
                    LumoraIcons.arrowsLeftRight,
                    size: 20,
                    color: LumoraColors.onPaper,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _LeftClipper extends CustomClipper<Rect> {
  const _LeftClipper(this.split);

  final double split;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(_LeftClipper old) => old.split != split;
}

/// Asks before something that cannot be undone, or before leaving.
Future<bool> confirmLumora(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(
            children: [
              Expanded(
                child: LumoraButton(
                  label: 'Cancel',
                  tonal: true,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LumoraButton(
                  label: action,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    ) ??
    false;
