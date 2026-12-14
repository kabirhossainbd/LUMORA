import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/lumora_tokens.dart';

class LumoraShutterButton extends StatefulWidget {
  const LumoraShutterButton({
    super.key,
    required this.isVideoMode,
    required this.isRecording,
    required this.enabled,
    required this.onTap,
  });

  final bool isVideoMode;
  final bool isRecording;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<LumoraShutterButton> createState() => _LumoraShutterButtonState();
}

class _LumoraShutterButtonState extends State<LumoraShutterButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final ringColor = widget.isVideoMode
        ? LumoraTokens.error
        : LumoraTokens.champagneGold;

    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.lightImpact();
              widget.onTap();
            }
          : null,
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: widget.enabled ? 1.0 : 0.35,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutQuad,
          scale: _pressed ? 0.95 : 1.0,
          child: Container(
            width: 76,
            height: 76,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 3),
              boxShadow: [
                BoxShadow(
                  color: ringColor.withValues(alpha: 0.25),
                  blurRadius: 16,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: widget.isRecording ? 28 : 60,
                height: widget.isRecording ? 28 : 60,
                decoration: BoxDecoration(
                  color: widget.isVideoMode
                      ? LumoraTokens.error
                      : LumoraTokens.pureWhite,
                  borderRadius: BorderRadius.circular(
                    widget.isRecording ? 8 : 30,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
