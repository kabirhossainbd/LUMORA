import 'package:flutter/material.dart';

import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';

const String lumoraSampleImage = 'assets/images/home_hero_bg.png';

/// Draws a picture with a look on it. The camera uses the look's full color table; its black,
/// red, green and blue corners give a color matrix that is close enough to choose by.
class LookFilter extends StatelessWidget {
  const LookFilter({
    super.key,
    required this.index,
    required this.child,
    this.strength = 1,
  });

  final int index;
  final double strength;
  final Widget child;

  static final List<List<double>?> _matrices = [
    for (final look in lumoraLutPresets) _matrixOf(look.cubeText),
  ];

  static List<double>? _matrixOf(String? cube) {
    if (cube == null) return null;
    final number = RegExp(r'^[\d.]+ [\d.]+ [\d.]+$');
    final corners = [
      for (final line in cube.split('\n'))
        if (number.hasMatch(line)) line.split(' ').map(double.parse).toList(),
    ];
    final black = corners[0];
    return [
      for (var c = 0; c < 3; c++) ...[
        for (final corner in const [1, 2, 4]) corners[corner][c] - black[c],
        0,
        black[c] * 255,
      ],
      0, 0, 0, 1, 0, //
    ];
  }

  @override
  Widget build(BuildContext context) {
    final matrix = _matrices[index];
    if (matrix == null || strength <= 0) return child;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        for (var i = 0; i < 20; i++)
          (i % 6 == 0 ? 1 - strength : 0) + matrix[i] * strength,
      ]),
      child: child,
    );
  }
}

/// A row of looks shown on a real picture. The chosen one stays in view.
class LookStrip extends StatefulWidget {
  const LookStrip({
    super.key,
    required this.selected,
    required this.onSelected,
    this.image = const AssetImage(lumoraSampleImage),
  });

  final int selected;
  final ValueChanged<int> onSelected;
  final ImageProvider image;

  @override
  State<LookStrip> createState() => _LookStripState();
}

class _LookStripState extends State<LookStrip> {
  static const double _extent = 74;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _center(jump: true));
  }

  @override
  void didUpdateWidget(LookStrip old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _center();
  }

  void _center({bool jump = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final target =
        (widget.selected * _extent - (position.viewportDimension - _extent) / 2)
            .clamp(0.0, position.maxScrollExtent);
    if (jump) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: LumoraMotion.normal,
        curve: LumoraMotion.enter,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final small = ResizeImage(
      widget.image,
      height: widget.image is AssetImage ? 480 : 200,
    );
    return SizedBox(
      height: 94,
      child: ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemExtent: _extent,
        itemCount: lumoraLutPresets.length,
        itemBuilder: (context, i) {
          final selected = i == widget.selected;
          return LumoraPress(
            onTap: () => widget.onSelected(i),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: LumoraMotion.normal,
                  curve: LumoraMotion.enter,
                  width: 64,
                  height: 64,
                  padding: EdgeInsets.all(selected ? 3 : 0),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: selected ? LumoraColors.rose : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(selected ? 13 : 17),
                    child: LookFilter(
                      index: i,
                      child: Transform.scale(
                        // The sample is mostly night sky; its sunlit peak shows a look.
                        scale: widget.image is AssetImage ? 2.4 : 1,
                        alignment: const Alignment(0.1, -0.1),
                        child: Image(
                          image: small,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0.5, 0),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  lumoraLutPresets[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LumoraText.small.copyWith(
                    color: dark
                        ? (selected ? Colors.white : LumoraColors.onInkMuted)
                        : (selected
                              ? LumoraColors.onPaper
                              : LumoraColors.onPaperMuted),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
