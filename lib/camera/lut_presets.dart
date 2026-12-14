class LumoraLutPreset {
  const LumoraLutPreset({
    required this.id,
    required this.name,
    required this.cubeText,
  });

  final String id;
  final String name;
  final String? cubeText;
}

const List<LumoraLutPreset> lumoraLutPresets = [
  LumoraLutPreset(id: 'none', name: 'Natural', cubeText: null),
  LumoraLutPreset(
    id: 'warm_cinema',
    name: 'Warm Cinema',
    cubeText: '''
TITLE "Lumora Warm Cinema 2x2"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.02 0.01 0.00
0.98 0.04 0.02
0.04 0.94 0.03
1.00 0.96 0.08
0.02 0.04 0.88
0.96 0.08 0.86
0.05 0.90 0.88
1.00 0.95 0.90
''',
  ),
  LumoraLutPreset(
    id: 'teal_orange',
    name: 'Teal & Orange',
    cubeText: '''
TITLE "Lumora Teal & Orange 2x2"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.00 0.04 0.06
1.00 0.12 0.02
0.02 0.90 0.12
1.00 0.95 0.15
0.00 0.10 0.95
0.92 0.18 0.90
0.04 0.88 0.95
1.00 0.96 0.92
''',
  ),
  LumoraLutPreset(
    id: 'noir_bw',
    name: 'Noir B&W',
    cubeText: '''
TITLE "Lumora Noir B&W 2x2"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.00 0.00 0.00
0.21 0.21 0.21
0.72 0.72 0.72
0.93 0.93 0.93
0.07 0.07 0.07
0.28 0.28 0.28
0.79 0.79 0.79
1.00 1.00 1.00
''',
  ),
];
