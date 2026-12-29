import 'package:flutter/material.dart';

import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_icons.dart';
import '../../core/design/lumora_tokens.dart';
import '../camera/widgets/camera_controls.dart';
import '../looks/look_widgets.dart';
import 'beauty_glyph.dart';
import 'beauty_settings.dart';
import 'photo_frames.dart';

enum _Tab {
  skin('Skin', BeautyGroup.skin),
  shape('Shape', BeautyGroup.shape),
  makeup('Makeup', BeautyGroup.makeup),
  filter('Filter', null),
  frame('Frame', null);

  const _Tab(this.label, this.group);

  final String label;
  final BeautyGroup? group;
}

/// Skin, face shape, makeup, filters and frames in one place.
class BeautyPanel extends StatefulWidget {
  const BeautyPanel({
    super.key,
    required this.settings,
    required this.onSettings,
    required this.look,
    required this.lookStrength,
    required this.onLook,
    required this.onLookStrength,
    required this.frame,
    required this.onFrame,
    required this.faceVisible,
  });

  final BeautySettings settings;
  final ValueChanged<BeautySettings> onSettings;
  final int look;
  final double lookStrength;
  final ValueChanged<int> onLook;
  final ValueChanged<double> onLookStrength;
  final PhotoFrame frame;
  final ValueChanged<PhotoFrame> onFrame;

  /// False while a tool that needs a face cannot find one.
  final bool faceVisible;

  @override
  State<BeautyPanel> createState() => _BeautyPanelState();
}

class _BeautyPanelState extends State<BeautyPanel> {
  _Tab _tab = _Tab.skin;
  final Map<BeautyGroup, BeautyTool> _selected = {
    BeautyGroup.skin: BeautyTool.smooth,
    BeautyGroup.shape: BeautyTool.slim,
    BeautyGroup.makeup: BeautyTool.lipstick,
  };

  bool _isOn(_Tab tab) => switch (tab) {
    _Tab.filter => widget.look != 0,
    _Tab.frame => widget.frame != PhotoFrame.none,
    _ => widget.settings.isGroupOn(tab.group!),
  };

  void _reset() => switch (_tab) {
    _Tab.filter => widget.onLook(0),
    _Tab.frame => widget.onFrame(PhotoFrame.none),
    _ => widget.onSettings(widget.settings.without(_tab.group!)),
  };

  void _pick(BeautyTool tool) {
    setState(() => _selected[tool.group] = tool);
    if (widget.settings[tool] == 0) {
      widget.onSettings(widget.settings.withStrength(tool, tool.start));
    }
  }

  @override
  Widget build(BuildContext context) => CameraPanel(
    padding: const EdgeInsets.fromLTRB(0, 12, 0, 4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: LumoraMotion.normal,
          curve: LumoraMotion.enter,
          alignment: Alignment.bottomCenter,
          child: AnimatedSwitcher(
            duration: LumoraMotion.normal,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [
                // The old page keeps its place but not its height.
                for (final old in previous)
                  Positioned(top: 0, left: 0, right: 0, child: old),
                ?current,
              ],
            ),
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: switch (_tab) {
                _Tab.filter => _filters(),
                _Tab.frame => _frames(),
                _ => _tools(_tab.group!),
              },
            ),
          ),
        ),
        // Below the tools, so the tabs stay in place while the height changes.
        Padding(
          padding: const EdgeInsets.only(left: 10, right: 6),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [for (final tab in _Tab.values) _tabButton(tab)],
                  ),
                ),
              ),
              LumoraPress(
                label: 'Reset',
                onTap: _isOn(_tab) ? _reset : null,
                child: AnimatedOpacity(
                  opacity: _isOn(_tab) ? 1 : 0.35,
                  duration: LumoraMotion.normal,
                  child: const SizedBox.square(
                    dimension: 44,
                    child: Icon(
                      LumoraIcons.arrowCounterClockwise,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _tabButton(_Tab tab) {
    final selected = tab == _tab;
    return Semantics(
      selected: selected,
      child: LumoraPress(
        onTap: () => setState(() => _tab = tab),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Column(
            children: [
              AnimatedDefaultTextStyle(
                duration: LumoraMotion.normal,
                style: LumoraText.label.copyWith(
                  color: selected ? Colors.white : LumoraColors.onInkMuted,
                ),
                child: Text(tab.label),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: LumoraMotion.normal,
                curve: LumoraMotion.enter,
                width: selected ? 16 : 5,
                height: 3,
                decoration: BoxDecoration(
                  color: selected
                      ? LumoraColors.rose
                      : _isOn(tab)
                      ? LumoraColors.peach
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tools(BeautyGroup group) {
    final tool = _selected[group]!;
    final colors = beautyColors[tool];
    final searching =
        tool.needsFace && widget.settings[tool] > 0 && !widget.faceVisible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LumoraSlider(
            label: tool.label,
            value: widget.settings[tool],
            onChanged: (v) =>
                widget.onSettings(widget.settings.withStrength(tool, v)),
          ),
        ),
        AnimatedSize(
          duration: LumoraMotion.normal,
          child: searching
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Show your face to the camera',
                    style: LumoraText.small.copyWith(color: LumoraColors.peach),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (tool == BeautyTool.bright) _brightArea(),
        if (colors != null)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                for (final (i, color) in colors.indexed)
                  _colorDot(tool, color, i + 1),
              ],
            ),
          ),
        SizedBox(
          height: 86,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [for (final t in BeautyTool.of(group)) _toolButton(t)],
          ),
        ),
      ],
    );
  }

  Widget _brightArea() => SizedBox(
    height: 40,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final (label, all) in const [
          ('Only skin', false),
          ('Whole photo', true),
        ])
          Semantics(
            selected: widget.settings.brightAll == all,
            child: LumoraPress(
              onTap: () =>
                  widget.onSettings(widget.settings.withBrightAll(all)),
              child: AnimatedContainer(
                duration: LumoraMotion.normal,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: widget.settings.brightAll == all
                      ? Colors.white
                      : LumoraColors.inkHigh,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  label,
                  style: LumoraText.small.copyWith(
                    color: widget.settings.brightAll == all
                        ? LumoraColors.onPaper
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _toolButton(BeautyTool tool) {
    final selected = _selected[tool.group] == tool;
    final active = widget.settings[tool] > 0;
    return Semantics(
      selected: selected,
      child: LumoraPress(
        onTap: () => _pick(tool),
        child: SizedBox(
          width: 66,
          child: Column(
            children: [
              AnimatedContainer(
                duration: LumoraMotion.normal,
                curve: LumoraMotion.enter,
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : LumoraColors.inkHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: BeautyGlyph(
                  tool,
                  color: selected ? LumoraColors.onPaper : Colors.white,
                  accent: switch (widget.settings.colorOf(tool)) {
                    null => null,
                    // Dark shades would vanish on the dark button.
                    final c when !selected => Color.lerp(c, Colors.white, 0.25),
                    final c => c,
                  },
                ),
              ),
              const SizedBox(height: 5),
              Text(
                tool.label,
                maxLines: 1,
                style: LumoraText.small.copyWith(
                  color: active
                      ? LumoraColors.peach
                      : selected
                      ? Colors.white
                      : LumoraColors.onInkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _colorDot(BeautyTool tool, Color color, int number) {
    final selected = widget.settings.colorOf(tool) == color;
    return Semantics(
      selected: selected,
      child: LumoraPress(
        label: '${tool.label} color $number',
        onTap: () {
          var next = widget.settings.withColor(tool, color);
          if (next[tool] == 0) next = next.withStrength(tool, tool.start);
          widget.onSettings(next);
        },
        child: SizedBox.square(
          dimension: 40,
          child: Center(
            child: AnimatedContainer(
              duration: LumoraMotion.normal,
              curve: LumoraMotion.spring,
              width: selected ? 32 : 26,
              height: selected ? 32 : 26,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: selected ? 3 : 0.8,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _filters() => Column(
    children: [
      if (widget.look != 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LumoraSlider(
            label: 'Strength',
            value: widget.lookStrength,
            onChanged: widget.onLookStrength,
          ),
        ),
      const SizedBox(height: 4),
      LookStrip(selected: widget.look, onSelected: widget.onLook),
    ],
  );

  Widget _frames() => SizedBox(
    height: 122,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      children: [
        for (final frame in PhotoFrame.values)
          Semantics(
            selected: frame == widget.frame,
            child: LumoraPress(
              onTap: () => widget.onFrame(frame),
              child: SizedBox(
                width: 72,
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: LumoraMotion.normal,
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: frame == widget.frame
                              ? LumoraColors.rose
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: CustomPaint(
                          foregroundPainter: PhotoFramePainter(frame),
                          child: const Image(
                            image: ResizeImage(
                              AssetImage('assets/images/home_hero_bg.png'),
                              height: 240,
                            ),
                            width: 54,
                            height: 72,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      frame.label,
                      maxLines: 1,
                      style: LumoraText.small.copyWith(
                        color: frame == widget.frame
                            ? Colors.white
                            : LumoraColors.onInkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
