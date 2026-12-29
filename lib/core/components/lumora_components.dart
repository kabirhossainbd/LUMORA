import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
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

/// A scale that slides under a fixed mark, with the value above it. It fills from [neutral]
/// and ticks at every long line; a double tap goes back to [neutral].
class LumoraSlider extends StatefulWidget {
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

  /// From one end of the scale to the other: one swipe, whatever the values are.
  static const double travel = 300;
  static const double height = 68;

  final double value;
  final ValueChanged<double> onChanged;
  final String label;
  final double min;
  final double max;
  final double neutral;
  final String Function(double)? format;

  @override
  State<LumoraSlider> createState() => _LumoraSliderState();
}

class _LumoraSliderState extends State<LumoraSlider>
    with SingleTickerProviderStateMixin {
  /// Where the finger has put the scale, until the owner has heard of it. A screen reports
  /// several touches per picture, so counting on from the owner's value would lose most of them.
  double? _held;
  double _startValue = 0;
  double _startX = 0;
  bool _dragging = false;
  bool _reporting = false;
  DateTime _lastTap = DateTime(0);

  /// The scale glides to values that did not come from dragging it.
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: LumoraMotion.normal,
    value: 1,
  );
  double _glideFrom = 0;

  double get value => _held ?? widget.value;
  double get _range => widget.max - widget.min;

  double _part(LumoraSlider of, double v) => (v - of.min) / (of.max - of.min);

  double get _shown {
    final to = _part(widget, value);
    return to +
        (_glideFrom - to) *
            (1 - LumoraMotion.enter.transform(_glide.value.clamp(0.0, 1.0)));
  }

  /// Between two short lines.
  double get _step => const [
    0.02, 0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, //
  ].firstWhere((s) => _range / s <= 66, orElse: () => _range / 50);

  String _text(double v) => widget.format?.call(v) ?? '${(v * 100).round()}';

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  void _set(double next, {bool glide = false}) {
    final clamped = next.clamp(widget.min, widget.max);
    final old = value;
    if (clamped == old) return;
    final mark = _step * 5;
    int marks(double v) => ((v - widget.neutral) / mark + 1e-6).floor();
    if (marks(old) != marks(clamped) ||
        clamped == widget.min ||
        clamped == widget.max) {
      HapticFeedback.selectionClick();
    }
    final from = _shown;
    setState(() => _held = clamped);
    if (glide) {
      _glideFrom = from;
      _glide.forward(from: 0);
    }
    // The owner hears of it once per picture, however fast the finger is.
    if (_reporting) return;
    _reporting = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) => _report());
  }

  void _report() {
    if (!_reporting || !mounted) return;
    _reporting = false;
    final held = _held;
    if (held != null && held != widget.value) widget.onChanged(held);
    if (!_dragging) setState(() => _held = null);
  }

  @override
  void didUpdateWidget(LumoraSlider old) {
    super.didUpdateWidget(old);
    final before = _part(old, _held ?? old.value);
    // The same scale now belongs to another tool.
    if (old.label != widget.label) {
      _held = null;
      _reporting = false;
      _lastTap = DateTime(0);
    }
    if (!_dragging && (before - _part(widget, value)).abs() > 0.001) {
      _glideFrom = before;
      _glide.forward(from: 0);
    }
  }

  void _release() {
    if (!mounted) return;
    _dragging = false;
    if (_reporting) {
      _report();
    } else {
      setState(() => _held = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = dark ? Colors.white : LumoraColors.onPaper;
    final step = _range / 20;
    return Semantics(
      slider: true,
      label: widget.label,
      value: _text(value),
      increasedValue: _text((value + step).clamp(widget.min, widget.max)),
      decreasedValue: _text((value - step).clamp(widget.min, widget.max)),
      onIncrease: () => _set(value + step, glide: true),
      onDecrease: () => _set(value - step, glide: true),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          dragStartBehavior: DragStartBehavior.down,
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            _dragging = true;
            // Caught while gliding, the scale stays where it is seen.
            _startValue = widget.min + _shown * _range;
            _startX = d.localPosition.dx;
            _glide.value = 1;
            _set(_startValue);
          },
          onHorizontalDragUpdate: (d) {
            final next =
                _startValue -
                (d.localPosition.dx - _startX) / LumoraSlider.travel * _range;
            _set(next);
            // Pulled past an end, it answers at once when the finger turns round.
            if (next < widget.min || next > widget.max) {
              _startValue = value;
              _startX = d.localPosition.dx;
            }
          },
          onHorizontalDragEnd: (_) => _release(),
          onHorizontalDragCancel: _release,
          onTapUp: (d) {
            // Counted here: a double-tap recognizer would hold back every tap.
            final now = DateTime.now();
            final again = now.difference(_lastTap) < kDoubleTapTimeout;
            _lastTap = again ? DateTime(0) : now;
            final off = d.localPosition.dx - box.maxWidth / 2;
            _set(
              again
                  ? widget.neutral
                  : value + off / LumoraSlider.travel * _range,
              glide: true,
            );
          },
          child: SizedBox(
            height: LumoraSlider.height,
            width: double.infinity,
            child: Column(
              children: [
                SizedBox(
                  height: 28,
                  child: Center(
                    child: Text(
                      _text(value),
                      maxLines: 1,
                      textScaler: TextScaler.noScaling,
                      style: LumoraText.number.copyWith(
                        fontSize: 20,
                        height: 1.2,
                        color: color,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _glide,
                      builder: (context, _) => CustomPaint(
                        size: Size.infinite,
                        painter: _ScalePainter(
                          at: _shown,
                          neutral: _part(widget, widget.neutral),
                          first: ((widget.min - widget.neutral) / _step - 1e-6)
                              .ceil(),
                          last: ((widget.max - widget.neutral) / _step + 1e-6)
                              .floor(),
                          gap: _step / _range,
                          color: color,
                          fill: dark ? LumoraColors.peach : LumoraColors.rose,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Positions are parts of the whole scale; lines are counted from [neutral].
class _ScalePainter extends CustomPainter {
  const _ScalePainter({
    required this.at,
    required this.neutral,
    required this.first,
    required this.last,
    required this.gap,
    required this.color,
    required this.fill,
  });

  final double at;
  final double neutral;
  final int first;
  final int last;
  final double gap;
  final Color color;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final y = size.height / 2;
    final line = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var i = first; i <= last; i++) {
      final part = neutral + i * gap;
      final x = middle + (part - at) * LumoraSlider.travel;
      if (x < 0 || x > size.width) continue;
      final long = i % 5 == 0;
      final filled = at >= neutral
          ? part >= neutral - 1e-6 && part <= at && at > neutral + 1e-6
          : part <= neutral + 1e-6 && part >= at;
      // Fades out towards both sides.
      final near = 1 - (x - middle).abs() / middle;
      final fade = (near * 2.6).clamp(0.0, 1.0);
      line.color = filled
          ? fill.withValues(alpha: fade)
          : color.withValues(alpha: (long ? 0.7 : 0.32) * fade);
      final half = i == 0
          ? 10.0
          : long
          ? 8.5
          : 5.0;
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), line);
    }
    canvas.drawLine(
      Offset(middle, y - 13),
      Offset(middle, y + 13),
      Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_ScalePainter old) =>
      old.at != at ||
      old.neutral != neutral ||
      old.first != first ||
      old.last != last ||
      old.gap != gap ||
      old.color != color ||
      old.fill != fill;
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
