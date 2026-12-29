import 'package:flutter/widgets.dart';

/// Phosphor icons (MIT, see assets/font/phosphor/LICENSE): one stroke weight everywhere,
/// filled where something is on.
abstract final class LumoraIcons {
  static const IconData aperture = IconData(0xe00a, fontFamily: 'Phosphor');
  static const IconData arrowClockwise = IconData(
    0xe036,
    fontFamily: 'Phosphor',
  );
  static const IconData arrowCounterClockwise = IconData(
    0xe038,
    fontFamily: 'Phosphor',
  );
  static const IconData arrowLeft = IconData(0xe058, fontFamily: 'Phosphor');
  static const IconData arrowRight = IconData(0xe06c, fontFamily: 'Phosphor');
  static const IconData arrowsLeftRight = IconData(
    0xe0a0,
    fontFamily: 'Phosphor',
  );
  static const IconData camera = IconData(0xe10e, fontFamily: 'Phosphor');
  static const IconData cameraFill = IconData(
    0xe10e,
    fontFamily: 'PhosphorFill',
  );
  static const IconData cameraRotate = IconData(0xe7a4, fontFamily: 'Phosphor');
  static const IconData cameraSlash = IconData(0xe110, fontFamily: 'Phosphor');
  static const IconData caretDown = IconData(0xe136, fontFamily: 'Phosphor');
  static const IconData caretRight = IconData(0xe13a, fontFamily: 'Phosphor');
  static const IconData caretUp = IconData(0xe13c, fontFamily: 'Phosphor');
  static const IconData chartBar = IconData(0xe150, fontFamily: 'Phosphor');
  static const IconData circleHalf = IconData(0xe18c, fontFamily: 'Phosphor');
  static const IconData clockClockwise = IconData(
    0xe19e,
    fontFamily: 'Phosphor',
  );
  static const IconData clockCounterClockwise = IconData(
    0xe1a0,
    fontFamily: 'Phosphor',
  );
  static const IconData columns = IconData(0xe546, fontFamily: 'Phosphor');
  static const IconData cpu = IconData(0xe610, fontFamily: 'Phosphor');
  static const IconData crosshair = IconData(0xe1d6, fontFamily: 'Phosphor');
  static const IconData downloadSimple = IconData(
    0xe20c,
    fontFamily: 'Phosphor',
  );
  static const IconData drop = IconData(0xe210, fontFamily: 'Phosphor');
  static const IconData export = IconData(0xeaf0, fontFamily: 'Phosphor');
  static const IconData eye = IconData(0xe220, fontFamily: 'Phosphor');
  static const IconData eyeSlash = IconData(0xe224, fontFamily: 'Phosphor');
  static const IconData fileImage = IconData(0xea24, fontFamily: 'Phosphor');
  static const IconData filmSlate = IconData(0xe8c2, fontFamily: 'Phosphor');
  static const IconData filmStrip = IconData(0xe792, fontFamily: 'Phosphor');
  static const IconData frameCorners = IconData(0xe626, fontFamily: 'Phosphor');
  static const IconData gauge = IconData(0xe628, fontFamily: 'Phosphor');
  static const IconData gearSix = IconData(0xe272, fontFamily: 'Phosphor');
  static const IconData gradient = IconData(0xeb42, fontFamily: 'Phosphor');
  static const IconData gridNine = IconData(0xec8c, fontFamily: 'Phosphor');
  static const IconData hardDrives = IconData(0xe2a0, fontFamily: 'Phosphor');
  static const IconData image = IconData(0xe2ca, fontFamily: 'Phosphor');
  static const IconData lightningFill = IconData(
    0xe2de,
    fontFamily: 'PhosphorFill',
  );
  static const IconData lightningSlash = IconData(
    0xe2e0,
    fontFamily: 'Phosphor',
  );
  static const IconData lock = IconData(0xe2fa, fontFamily: 'Phosphor');
  static const IconData magicWand = IconData(0xe6b6, fontFamily: 'Phosphor');
  static const IconData microphoneSlash = IconData(
    0xe328,
    fontFamily: 'Phosphor',
  );
  static const IconData moon = IconData(0xe330, fontFamily: 'Phosphor');
  static const IconData palette = IconData(0xe6c8, fontFamily: 'Phosphor');
  static const IconData pauseFill = IconData(
    0xe39e,
    fontFamily: 'PhosphorFill',
  );
  static const IconData playFill = IconData(0xe3d0, fontFamily: 'PhosphorFill');
  static const IconData repeat = IconData(0xe3f6, fontFamily: 'Phosphor');
  static const IconData ruler = IconData(0xe6b8, fontFamily: 'Phosphor');
  static const IconData slidersHorizontal = IconData(
    0xe434,
    fontFamily: 'Phosphor',
  );
  static const IconData sparkle = IconData(0xe6a2, fontFamily: 'Phosphor');
  static const IconData speakerHigh = IconData(0xe44a, fontFamily: 'Phosphor');
  static const IconData speakerSlash = IconData(0xe45a, fontFamily: 'Phosphor');
  static const IconData squareHalf = IconData(0xe462, fontFamily: 'Phosphor');
  static const IconData squaresFour = IconData(0xe464, fontFamily: 'Phosphor');
  static const IconData sun = IconData(0xe472, fontFamily: 'Phosphor');
  static const IconData sunHorizon = IconData(0xe5b6, fontFamily: 'Phosphor');
  static const IconData thermometerSimple = IconData(
    0xe5cc,
    fontFamily: 'Phosphor',
  );
  static const IconData timer = IconData(0xe492, fontFamily: 'Phosphor');
  static const IconData trash = IconData(0xe4a6, fontFamily: 'Phosphor');
  static const IconData triangle = IconData(0xe4b0, fontFamily: 'Phosphor');
  static const IconData vibrate = IconData(0xe4d8, fontFamily: 'Phosphor');
  static const IconData videoCamera = IconData(0xe4da, fontFamily: 'Phosphor');
  static const IconData x = IconData(0xe4f6, fontFamily: 'Phosphor');
}

/// The two layers of a two-tone icon.
class LumoraDuotoneData {
  const LumoraDuotoneData(this.line, this.tint);

  final IconData line;
  final IconData tint;
}

abstract final class LumoraDuotone {
  static const LumoraDuotoneData camera = LumoraDuotoneData(
    IconData(0xe10f, fontFamily: 'PhosphorDuotone'),
    IconData(0xe10e, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData flower = LumoraDuotoneData(
    IconData(0xe75f, fontFamily: 'PhosphorDuotone'),
    IconData(0xe75e, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData gauge = LumoraDuotoneData(
    IconData(0xe629, fontFamily: 'PhosphorDuotone'),
    IconData(0xe628, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData images = LumoraDuotoneData(
    IconData(0xe837, fontFamily: 'PhosphorDuotone'),
    IconData(0xe836, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData microphone = LumoraDuotoneData(
    IconData(0xe327, fontFamily: 'PhosphorDuotone'),
    IconData(0xe326, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData microphoneSlash = LumoraDuotoneData(
    IconData(0xe329, fontFamily: 'PhosphorDuotone'),
    IconData(0xe328, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData moonStars = LumoraDuotoneData(
    IconData(0xe58f, fontFamily: 'PhosphorDuotone'),
    IconData(0xe58e, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData pause = LumoraDuotoneData(
    IconData(0xe39f, fontFamily: 'PhosphorDuotone'),
    IconData(0xe39e, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData play = LumoraDuotoneData(
    IconData(0xe3d1, fontFamily: 'PhosphorDuotone'),
    IconData(0xe3d0, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData slidersHorizontal = LumoraDuotoneData(
    IconData(0xe435, fontFamily: 'PhosphorDuotone'),
    IconData(0xe434, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData smiley = LumoraDuotoneData(
    IconData(0xe437, fontFamily: 'PhosphorDuotone'),
    IconData(0xe436, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData sparkle = LumoraDuotoneData(
    IconData(0xe6a3, fontFamily: 'PhosphorDuotone'),
    IconData(0xe6a2, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData userFocus = LumoraDuotoneData(
    IconData(0xe6fd, fontFamily: 'PhosphorDuotone'),
    IconData(0xe6fc, fontFamily: 'PhosphorDuotone'),
  );
  static const LumoraDuotoneData videoCamera = LumoraDuotoneData(
    IconData(0xe4db, fontFamily: 'PhosphorDuotone'),
    IconData(0xe4da, fontFamily: 'PhosphorDuotone'),
  );
}

/// A line icon over a soft tint of [tint], or of [color] when that is not given.
class LumoraDuotoneIcon extends StatelessWidget {
  const LumoraDuotoneIcon(
    this.icon, {
    super.key,
    required this.color,
    this.tint,
    this.size = 24,
  });

  final LumoraDuotoneData icon;
  final Color color;
  final Color? tint;
  final double size;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Icon(icon.tint, size: size, color: tint ?? color.withValues(alpha: 0.28)),
      Icon(icon.line, size: size, color: color),
    ],
  );
}
