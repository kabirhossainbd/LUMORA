class LumoraLutPreset {
  const LumoraLutPreset({
    required this.id,
    required this.name,
    required this.cubeText,
  });

  final String id;
  final String name;

  /// A .cube file, or null for the untouched picture.
  final String? cubeText;
}

const List<LumoraLutPreset> lumoraLutPresets = [
  LumoraLutPreset(id: 'none', name: 'Natural', cubeText: null),
  LumoraLutPreset(
    id: 'rosy',
    name: 'Rosy',
    cubeText: '''
TITLE "Lumora Rosy"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.050 0.020 0.035
1.000 0.020 0.035
0.050 0.946 0.035
1.000 0.946 0.035
0.050 0.020 0.966
1.000 0.020 0.966
0.050 0.946 0.966
1.000 0.946 0.966
''',
  ),
  LumoraLutPreset(
    id: 'peach',
    name: 'Peach',
    cubeText: '''
TITLE "Lumora Peach"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.050 0.030 0.020
0.955 0.042 0.031
0.091 0.941 0.057
0.996 0.952 0.068
0.054 0.034 0.834
0.959 0.046 0.845
0.095 0.945 0.871
1.000 0.956 0.882
''',
  ),
  LumoraLutPreset(
    id: 'golden',
    name: 'Golden',
    cubeText: '''
TITLE "Lumora Golden"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.020 0.010 0.000
1.000 0.000 0.000
0.000 0.962 0.000
1.000 0.946 0.000
0.014 0.005 0.838
1.000 0.000 0.825
0.000 0.956 0.793
1.000 0.941 0.780
''',
  ),
  LumoraLutPreset(
    id: 'cloud',
    name: 'Cloud',
    cubeText: '''
TITLE "Lumora Cloud"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.060 0.070 0.100
0.860 0.093 0.123
0.136 0.950 0.177
0.936 0.974 0.200
0.068 0.078 0.900
0.868 0.101 0.923
0.143 0.958 0.977
0.944 0.981 1.000
''',
  ),
  LumoraLutPreset(
    id: 'vivid',
    name: 'Vivid',
    cubeText: '''
TITLE "Lumora Vivid"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.000 0.000 0.000
1.000 0.000 0.000
0.000 1.000 0.000
1.000 1.000 0.000
0.000 0.000 1.000
1.000 0.000 1.000
0.000 1.000 1.000
1.000 1.000 1.000
''',
  ),
  LumoraLutPreset(
    id: 'warm_cinema',
    name: 'Warm Cinema',
    cubeText: '''
TITLE "Lumora Warm Cinema"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.020 0.010 0.000
0.980 0.040 0.020
0.040 0.940 0.030
1.000 0.960 0.080
0.020 0.040 0.880
0.960 0.080 0.860
0.050 0.900 0.880
1.000 0.950 0.900
''',
  ),
  LumoraLutPreset(
    id: 'teal_orange',
    name: 'Teal & Orange',
    cubeText: '''
TITLE "Lumora Teal & Orange"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.000 0.040 0.060
1.000 0.120 0.020
0.020 0.900 0.120
1.000 0.950 0.150
0.000 0.100 0.950
0.920 0.180 0.900
0.040 0.880 0.950
1.000 0.960 0.920
''',
  ),
  LumoraLutPreset(
    id: 'vintage',
    name: 'Vintage',
    cubeText: '''
TITLE "Lumora Vintage"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.100 0.075 0.065
0.774 0.129 0.113
0.289 0.853 0.225
0.963 0.908 0.273
0.119 0.093 0.605
0.793 0.148 0.653
0.308 0.872 0.765
0.982 0.926 0.813
''',
  ),
  LumoraLutPreset(
    id: 'soft_mono',
    name: 'Soft Mono',
    cubeText: '''
TITLE "Lumora Soft Mono"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.070 0.070 0.070
0.258 0.258 0.258
0.702 0.702 0.702
0.890 0.890 0.890
0.134 0.134 0.134
0.322 0.322 0.322
0.766 0.766 0.766
0.954 0.954 0.954
''',
  ),
  LumoraLutPreset(
    id: 'noir_bw',
    name: 'Noir B&W',
    cubeText: '''
TITLE "Lumora Noir B&W"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.000 0.000 0.000
0.210 0.210 0.210
0.720 0.720 0.720
0.930 0.930 0.930
0.070 0.070 0.070
0.280 0.280 0.280
0.790 0.790 0.790
1.000 1.000 1.000
''',
  ),
];
