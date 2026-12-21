import 'package:flutter/material.dart';

import 'lumora_tokens.dart';

/// Unified LUMORA Iconography Registry.
/// Enforces a single cohesive rounded icon family (`Icons.*_rounded`) with
/// consistent visual weight, sizing, and active/inactive/disabled states.
class LumoraIcons {
  LumoraIcons._();

  // Standard Optical Sizes
  static const double sizeSm = 15.0;
  static const double sizeMd = 19.0;
  static const double sizeLg = 22.0;
  static const double sizeXl = 26.0;

  // Core Camera & Video
  static const IconData camera = Icons.photo_camera_rounded;
  static const IconData video = Icons.videocam_rounded;
  static const IconData videoOff = Icons.videocam_off_rounded;
  static const IconData switchCamera = Icons.cameraswitch_rounded;
  static const IconData flashOn = Icons.flash_on_rounded;
  static const IconData flashOff = Icons.flash_off_rounded;
  static const IconData focus = Icons.center_focus_strong_rounded;
  static const IconData zoom = Icons.straighten_rounded;
  static const IconData timer = Icons.timer_rounded;

  // Pro Controls & Metering
  static const IconData tune = Icons.tune_rounded;
  static const IconData iso = Icons.iso_rounded;
  static const IconData shutter = Icons.shutter_speed_rounded;
  static const IconData exposure = Icons.exposure_rounded;
  static const IconData whiteBalance = Icons.wb_sunny_rounded;
  static const IconData contrast = Icons.contrast_rounded;
  static const IconData stabilizer = Icons.video_stable_rounded;

  // Media, Editing & LUTs
  static const IconData gallery = Icons.photo_library_rounded;
  static const IconData edit = Icons.auto_fix_high_rounded;
  static const IconData lut = Icons.auto_awesome_rounded;
  static const IconData compare = Icons.compare_rounded;
  static const IconData rotate = Icons.rotate_right_rounded;
  static const IconData download = Icons.download_rounded;
  static const IconData share = Icons.ios_share_rounded;
  static const IconData delete = Icons.delete_outline_rounded;

  // Transport & Audio
  static const IconData play = Icons.play_arrow_rounded;
  static const IconData pause = Icons.pause_rounded;
  static const IconData replay5 = Icons.replay_5_rounded;
  static const IconData forward5 = Icons.forward_5_rounded;
  static const IconData speed = Icons.speed_rounded;
  static const IconData repeat = Icons.repeat_rounded;
  static const IconData micOn = Icons.mic_rounded;
  static const IconData micOff = Icons.mic_off_rounded;
  static const IconData volumeOn = Icons.volume_up_rounded;
  static const IconData volumeOff = Icons.volume_off_rounded;

  // Modes
  static const IconData portrait = Icons.portrait_rounded;
  static const IconData night = Icons.nightlight_rounded;
  static const IconData slowMo = Icons.slow_motion_video_rounded;
  static const IconData macro = Icons.filter_vintage_rounded;
  static const IconData timeLapse = Icons.timelapse_rounded;
  static const IconData panorama = Icons.panorama_rounded;
  static const IconData hdr = Icons.hdr_on_rounded;

  // Navigation & System
  static const IconData back = Icons.arrow_back_ios_new_rounded;
  static const IconData close = Icons.close_rounded;
  static const IconData check = Icons.check_rounded;
  static const IconData refresh = Icons.refresh_rounded;
  static const IconData settings = Icons.settings_rounded;
  static const IconData cleanHud = Icons.visibility_rounded;
  static const IconData cleanHudOff = Icons.visibility_off_rounded;
  static const IconData grid = Icons.grid_view_rounded;
  static const IconData list = Icons.view_list_rounded;
  static const IconData highQuality = Icons.high_quality_rounded;
  static const IconData codec = Icons.movie_creation_rounded;
  static const IconData aspect = Icons.aspect_ratio_rounded;
  static const IconData cpu = Icons.memory_rounded;
  static const IconData crown = Icons.workspace_premium_rounded;
  static const IconData verified = Icons.verified_rounded;
  static const IconData chevronRight = Icons.chevron_right_rounded;
  static const IconData more = Icons.more_horiz_rounded;
  static const IconData power = Icons.power_settings_new_rounded;
}

class LumoraIcon extends StatelessWidget {
  const LumoraIcon(
    this.icon, {
    super.key,
    this.size = LumoraIcons.sizeMd,
    this.active = false,
    this.disabled = false,
    this.color,
  });

  final IconData icon;
  final double size;
  final bool active;
  final bool disabled;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ??
        (disabled
            ? LumoraTokens.disabled
            : (active ? LumoraTokens.champagneGold : LumoraTokens.warmIvory));
    return Icon(icon, size: size, color: resolved);
  }
}
