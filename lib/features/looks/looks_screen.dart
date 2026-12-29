import 'package:flutter/material.dart';

import '../../core/design/lumora_icons.dart';
import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import 'look_widgets.dart';

/// Try the looks on a picture before going to the camera.
class LumoraLooksScreen extends StatefulWidget {
  const LumoraLooksScreen({
    super.key,
    required this.initialIndex,
    required this.onUse,
    this.image,
  });

  final int initialIndex;

  /// The latest photo, or null to use the sample picture.
  final ImageProvider? image;
  final void Function(int index, double strength) onUse;

  @override
  State<LumoraLooksScreen> createState() => _LumoraLooksScreenState();
}

class _LumoraLooksScreenState extends State<LumoraLooksScreen> {
  late int _index = widget.initialIndex == 0 ? 1 : widget.initialIndex;
  double _strength = 1;

  @override
  Widget build(BuildContext context) {
    final image = widget.image ?? const AssetImage(lumoraSampleImage);
    final picture = Image(
      image: ResizeImage(image, height: 1200),
      fit: BoxFit.cover,
      alignment: const Alignment(0.55, 0),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Looks')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: LumoraCompare(
                    before: picture,
                    after: LookFilter(
                      index: _index,
                      strength: _strength,
                      child: picture,
                    ),
                  ),
                ),
              ),
            ),
            LookStrip(
              selected: _index,
              image: image,
              onSelected: (i) => setState(() => _index = i),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: LumoraSlider(
                label: 'Strength',
                value: _strength,
                onChanged: (v) => setState(() => _strength = v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: LumoraButton(
                  label: 'Shoot with ${lumoraLutPresets[_index].name}',
                  icon: LumoraIcons.cameraFill,
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onUse(_index, _strength);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
