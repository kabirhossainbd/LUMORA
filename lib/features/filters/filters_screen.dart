import 'package:flutter/material.dart';

import '../../camera/lut_presets.dart';
import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';

class LumoraFiltersScreen extends StatefulWidget {
  const LumoraFiltersScreen({
    super.key,
    required this.initialPresetIndex,
    required this.initialIntensity,
    required this.onApplyPreset,
  });

  final int initialPresetIndex;
  final double initialIntensity;
  final void Function(int presetIndex, double intensity) onApplyPreset;

  @override
  State<LumoraFiltersScreen> createState() => _LumoraFiltersScreenState();
}

class _LumoraFiltersScreenState extends State<LumoraFiltersScreen> {
  static const List<String> _categories = [
    'All',
    'Cinematic',
    'Film',
    'Mono',
  ];

  String _selectedCategory = 'All';
  late int _selectedIndex = widget.initialPresetIndex;
  late double _intensity = widget.initialIntensity;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LumoraTokens.background,
      appBar: AppBar(
        backgroundColor: LumoraTokens.background,
        surfaceTintColor: Colors.transparent,
        title: const Text('Cinematic Filters'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(LumoraTokens.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in _categories)
                    Padding(
                      padding: const EdgeInsets.only(right: LumoraTokens.sm),
                      child: ChoiceChip(
                        label: Text(cat),
                        selected: _selectedCategory == cat,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = cat),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: LumoraTokens.lg),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.25,
                ),
                itemCount: lumoraLutPresets.length,
                itemBuilder: (ctx, i) {
                  final preset = lumoraLutPresets[i];
                  final selected = _selectedIndex == i;
                  return InkWell(
                    onTap: () => setState(() => _selectedIndex = i),
                    borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
                    child: Container(
                      padding: const EdgeInsets.all(LumoraTokens.md),
                      decoration: BoxDecoration(
                        color: LumoraTokens.graphite,
                        borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
                        border: Border.all(
                          color: selected
                              ? LumoraTokens.champagneGold
                              : LumoraTokens.border,
                          width: selected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (preset.cubeText != null)
                            const Align(
                              alignment: Alignment.topRight,
                              child: LumoraBadge(
                                label: 'LUT',
                                isCreativeAccent: true,
                              ),
                            ),
                          const Spacer(),
                          Text(
                            preset.name,
                            style: TextStyle(
                              fontFamily: LumoraTokens.fontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? LumoraTokens.champagneGold
                                  : LumoraTokens.pureWhite,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            preset.cubeText == null ? 'Bypass LUT' : '3D .cube LUT',
                            style: LumoraTokens.caption,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            LumoraSlider(
              label: 'Intensity',
              value: _intensity,
              min: 0.0,
              max: 1.0,
              valueLabel: '${(_intensity * 100).round()}%',
              onChanged: (v) => setState(() => _intensity = v),
            ),
            const SizedBox(height: LumoraTokens.md),
            SizedBox(
              width: double.infinity,
              child: LumoraButton(
                label: 'Apply Filter',
                icon: Icons.check,
                onPressed: () {
                  widget.onApplyPreset(_selectedIndex, _intensity);
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
