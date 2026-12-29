import 'package:flutter/material.dart';

import '../../core/components/lumora_components.dart';
import '../../core/design/lumora_tokens.dart';

/// White for photos, red for video, and a red square while recording.
class LumoraShutterButton extends StatelessWidget {
  const LumoraShutterButton({
    super.key,
    required this.isVideoMode,
    required this.isRecording,
    required this.enabled,
    required this.onTap,
    this.busy = false,
  });

  final bool isVideoMode;
  final bool isRecording;
  final bool enabled;

  /// A photo is being taken or finished.
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final core = isRecording ? 30.0 : (busy ? 50.0 : 60.0);
    return LumoraPress(
      onTap: enabled ? onTap : null,
      scale: 0.88,
      label: isRecording
          ? 'Stop recording'
          : (isVideoMode ? 'Start recording' : 'Take photo'),
      child: AnimatedOpacity(
        duration: LumoraMotion.normal,
        opacity: enabled ? 1 : 0.4,
        child: SizedBox.square(
          dimension: 78,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const DecoratedBox(
                decoration: ShapeDecoration(
                  shape: CircleBorder(
                    side: BorderSide(color: Colors.white, width: 4),
                  ),
                ),
                child: SizedBox.expand(),
              ),
              if (busy)
                const SizedBox.square(
                  dimension: 74,
                  child: CircularProgressIndicator(
                    strokeWidth: 4,
                    color: LumoraColors.rose,
                  ),
                ),
              AnimatedContainer(
                duration: LumoraMotion.normal,
                curve: LumoraMotion.spring,
                width: core,
                height: core,
                decoration: BoxDecoration(
                  color: isVideoMode ? LumoraColors.recording : Colors.white,
                  borderRadius: BorderRadius.circular(isRecording ? 9 : 32),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
