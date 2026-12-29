import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/lumora_tokens.dart';
import '../camera_mode.dart';

/// Camera modes on a strip that snaps the chosen one to the middle.
class ModeCarousel extends StatefulWidget {
  const ModeCarousel({
    super.key,
    required this.modes,
    required this.selected,
    required this.onSelected,
  });

  final List<LumoraCameraMode> modes;
  final LumoraCameraMode selected;
  final ValueChanged<LumoraCameraMode> onSelected;

  @override
  State<ModeCarousel> createState() => _ModeCarouselState();
}

class _ModeCarouselState extends State<ModeCarousel> {
  late final PageController _controller = PageController(
    initialPage: _index,
    viewportFraction: 0.215,
  );

  int get _index =>
      widget.modes.indexOf(widget.selected).clamp(0, widget.modes.length - 1);

  @override
  void didUpdateWidget(ModeCarousel old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected &&
        old.modes.length == widget.modes.length) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (_controller.page?.round() == _index) return;
      _controller.animateToPage(
        _index,
        duration: LumoraMotion.slow,
        curve: LumoraMotion.enter,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(int index) {
    final mode = widget.modes[index];
    if (mode == widget.selected) return;
    HapticFeedback.selectionClick();
    widget.onSelected(mode);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: Stack(
      alignment: Alignment.bottomCenter,
      children: [
        // Only a finished swipe changes the mode, not every label it passes.
        NotificationListener<ScrollEndNotification>(
          onNotification: (_) {
            final page = _controller.page?.round();
            if (page != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && page < widget.modes.length) _select(page);
              });
            }
            return false;
          },
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.modes.length,
            itemBuilder: (context, i) => Semantics(
              button: true,
              selected: i == _index,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _select(i),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final page = _controller.position.haveDimensions
                        ? _controller.page!
                        : _index.toDouble();
                    final distance = (page - i).abs().clamp(0.0, 1.0);
                    return Opacity(
                      opacity: 1 - 0.42 * distance,
                      child: Transform.scale(
                        scale: 1.08 - 0.08 * distance,
                        child: child,
                      ),
                    );
                  },
                  child: Center(
                    child: Text(
                      widget.modes[i].label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: LumoraText.label.copyWith(
                        fontSize: 14,
                        color: Colors.white,
                        shadows: const [
                          Shadow(color: Color(0x80000000), blurRadius: 6),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: LumoraColors.rose,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: 6),
          ),
        ),
      ],
    ),
  );
}
