import '../../core/design/lumora_icons.dart';

/// In the order they are swiped through.
enum LumoraCameraMode {
  slowMo('Slow-mo', LumoraDuotone.gauge),
  video('Video', LumoraDuotone.videoCamera),
  photo('Photo', LumoraDuotone.camera),
  portrait('Portrait', LumoraDuotone.userFocus),
  night('Night', LumoraDuotone.moonStars),
  macro('Macro', LumoraDuotone.flower),
  pro('Pro', LumoraDuotone.slidersHorizontal);

  const LumoraCameraMode(this.label, this.icon);

  final String label;
  final LumoraDuotoneData icon;

  bool get isVideo => this == video || this == slowMo;
}
