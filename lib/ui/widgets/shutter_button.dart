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

class _LumoraShutterButtonState extends State<LumoraShutterButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.isRecording) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant LumoraShutterButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !oldWidget.isRecording) {
      _pulseController.repeat(reverse: true);
    } else if (!widget.isRecording && oldWidget.isRecording) {
      _pulseController.stop();
      _pulseController.value = 0.0;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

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
          scale: _pressed ? 0.94 : 1.0,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final pulse = widget.isRecording ? _pulseController.value : 0.0;
                return Container(
                  width: 78,
                  height: 78,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ringColor.withValues(
                        alpha: widget.isRecording ? (0.65 + 0.35 * pulse) : 1.0,
                      ),
                      width: widget.isRecording ? (3.0 + 1.2 * pulse) : 3.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: ringColor.withValues(
                          alpha: widget.isRecording
                              ? (0.25 + 0.35 * pulse)
                              : 0.25,
                        ),
                        blurRadius: widget.isRecording ? (16 + 12 * pulse) : 16,
                        spreadRadius: widget.isRecording ? (1 + 3 * pulse) : 1,
                      ),
                    ],
                  ),
                  child: Transform.scale(
                    scale: widget.isRecording ? (1.0 - 0.06 * pulse) : 1.0,
                    child: child,
                  ),
                );
              },
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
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
      ),
    );
  }
}
