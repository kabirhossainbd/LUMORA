import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/lumora_tokens.dart';

class LumoraPrimaryButton extends StatelessWidget {
  const LumoraPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: LumoraTokens.champagneGold,
        foregroundColor: LumoraTokens.obsidianBlack,
        disabledBackgroundColor: LumoraTokens.disabled,
        padding: const EdgeInsets.symmetric(
          horizontal: LumoraTokens.lg,
          vertical: LumoraTokens.md,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
        ),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: LumoraTokens.sm),
          ],
          Text(
            label,
            style: const TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class LumoraSecondaryButton extends StatelessWidget {
  const LumoraSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        backgroundColor: LumoraTokens.elevatedSurface,
        foregroundColor: LumoraTokens.titaniumSilver,
        side: const BorderSide(color: LumoraTokens.border),
        padding: const EdgeInsets.symmetric(
          horizontal: LumoraTokens.lg,
          vertical: LumoraTokens.md,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
        ),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: LumoraTokens.sm),
          ],
          Text(
            label,
            style: const TextStyle(
              fontFamily: LumoraTokens.fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class LumoraButton extends StatelessWidget {
  const LumoraButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isSecondary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    if (isSecondary) {
      return LumoraSecondaryButton(
        label: label,
        onPressed: onPressed,
        icon: icon,
      );
    }
    return LumoraPrimaryButton(
      label: label,
      onPressed: onPressed,
      icon: icon,
    );
  }
}

class LumoraCard extends StatelessWidget {
  const LumoraCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(LumoraTokens.lg),
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: LumoraTokens.graphite,
        borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
        border: Border.all(color: borderColor ?? LumoraTokens.border),
      ),
      child: child,
    );
  }
}

class LumoraPremiumCard extends StatelessWidget {
  const LumoraPremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(LumoraTokens.lg),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LumoraTokens.darkSurfaceGradient,
        borderRadius: BorderRadius.circular(LumoraTokens.radiusLg),
        border: Border.all(color: LumoraTokens.champagneGold.withValues(alpha: 0.45)),
      ),
      child: child,
    );
  }
}

class LumoraBadge extends StatelessWidget {
  const LumoraBadge({
    super.key,
    required this.label,
    this.highlighted = false,
    this.isCreativeAccent = false,
  });

  final String label;
  final bool highlighted;
  final bool isCreativeAccent;

  @override
  Widget build(BuildContext context) {
    final color = isCreativeAccent
        ? LumoraTokens.electricViolet
        : (highlighted
            ? LumoraTokens.champagneGold
            : LumoraTokens.mutedGrey);
    final bg = isCreativeAccent
        ? LumoraTokens.electricVioletSoft
        : (highlighted
            ? LumoraTokens.champagneGoldSoft
            : LumoraTokens.elevatedSurface);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: (highlighted || isCreativeAccent) ? color : LumoraTokens.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: LumoraTokens.fontFamily,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class LumoraLoadingIndicator extends StatelessWidget {
  const LumoraLoadingIndicator({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CircularProgressIndicator(
        strokeWidth: 2.2,
        color: LumoraTokens.champagneGold,
      ),
    );
  }
}

class LumoraSlider extends StatelessWidget {
  const LumoraSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 74,
          child: Text(label, style: LumoraTokens.caption),
        ),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max),
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            valueLabel,
            textAlign: TextAlign.end,
            style: LumoraTokens.telemetryReadout,
          ),
        ),
      ],
    );
  }
}

class HistogramView extends StatelessWidget {
  const HistogramView({super.key, required this.bins, this.height = 42});

  final List<double> bins;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: LumoraTokens.graphite.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(LumoraTokens.radiusSm),
        border: Border.all(color: LumoraTokens.border),
      ),
      child: CustomPaint(
        size: Size(double.infinity, height - 8),
        painter: _HistogramBarsPainter(bins),
      ),
    );
  }
}

class _HistogramBarsPainter extends CustomPainter {
  _HistogramBarsPainter(this.bins);

  final List<double> bins;

  @override
  void paint(Canvas canvas, Size size) {
    if (bins.isEmpty) return;
    final barW = size.width / bins.length;
    final paint = Paint()..color = LumoraTokens.champagneGold;
    for (var i = 0; i < bins.length; i++) {
      final h = (bins[i].clamp(0.0, 1.0)) * size.height;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * barW,
            size.height - h,
            (barW - 1).clamp(1.0, 10.0),
            h,
          ),
          const Radius.circular(1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HistogramBarsPainter oldDelegate) =>
      oldDelegate.bins != bins;
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(LumoraTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: LumoraTokens.mutedGrey),
            const SizedBox(height: LumoraTokens.md),
            Text(title, style: LumoraTokens.titleMedium),
            const SizedBox(height: LumoraTokens.xs),
            Text(
              subtitle,
              style: LumoraTokens.caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(LumoraTokens.xl),
        child: LumoraCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.videocam_off_outlined,
                color: LumoraTokens.mutedGrey,
                size: 40,
              ),
              const SizedBox(height: LumoraTokens.md),
              Text(
                message,
                style: LumoraTokens.caption,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: LumoraTokens.lg),
              LumoraPrimaryButton(label: 'Retry', onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}

class LumoraGlassPanel extends StatelessWidget {
  const LumoraGlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.radius = LumoraTokens.radiusPill,
    this.color = LumoraTokens.glassDark,
    this.borderColor = LumoraTokens.glassBorder,
    this.shadows,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color color;
  final Color borderColor;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: LumoraTokens.durationFast,
      curve: LumoraTokens.curveStandard,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
        boxShadow: shadows,
      ),
      child: child,
    );
  }
}

class LumoraHapticControl extends StatefulWidget {
  const LumoraHapticControl({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.pressedScale = 0.94,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final double pressedScale;

  @override
  State<LumoraHapticControl> createState() => _LumoraHapticControlState();
}

class _LumoraHapticControlState extends State<LumoraHapticControl> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: active ? (_) => setState(() => _pressed = true) : null,
      onTapUp: active
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.selectionClick();
              widget.onTap?.call();
            }
          : null,
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedOpacity(
        duration: LumoraTokens.durationFast,
        opacity: active ? 1.0 : 0.42,
        child: AnimatedScale(
          duration: LumoraTokens.durationFast,
          curve: LumoraTokens.curveSnappy,
          scale: _pressed ? widget.pressedScale : 1.0,
          child: widget.child,
        ),
      ),
    );
  }
}

class LumoraPremiumButton extends StatelessWidget {
  const LumoraPremiumButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isPrimary = true,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isPrimary;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;
    return LumoraHapticControl(
      enabled: enabled,
      pressedScale: 0.97,
      onTap: enabled ? onPressed : null,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: LumoraTokens.lg),
        decoration: BoxDecoration(
          gradient: (isPrimary && enabled) ? LumoraTokens.goldGradient : null,
          color: isPrimary
              ? (enabled ? null : LumoraTokens.disabled)
              : LumoraTokens.elevatedSurface,
          borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
          border: Border.all(
            color: isPrimary ? Colors.transparent : LumoraTokens.border,
          ),
          boxShadow: (isPrimary && enabled) ? LumoraTokens.goldGlow : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: isPrimary
                      ? LumoraTokens.obsidianBlack
                      : LumoraTokens.champagneGold,
                ),
              )
            else if (icon != null) ...[
              Icon(
                icon,
                size: 18,
                color: isPrimary
                    ? LumoraTokens.obsidianBlack
                    : LumoraTokens.titaniumSilver,
              ),
              const SizedBox(width: LumoraTokens.sm),
            ],
            if (!isLoading)
              Text(
                label,
                style: TextStyle(
                  fontFamily: LumoraTokens.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isPrimary
                      ? LumoraTokens.obsidianBlack
                      : LumoraTokens.pureWhite,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class LumoraAnimatedTab<T> extends StatelessWidget {
  const LumoraAnimatedTab({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
  });

  final List<(T value, String label)> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: LumoraTokens.surface,
        borderRadius: BorderRadius.circular(LumoraTokens.radiusMd),
        border: Border.all(color: LumoraTokens.border),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(item.$1);
                },
                child: AnimatedContainer(
                  duration: LumoraTokens.durationNormal,
                  curve: LumoraTokens.curveSnappy,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selectedValue == item.$1
                        ? LumoraTokens.champagneGoldSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selectedValue == item.$1
                          ? LumoraTokens.goldBorder
                          : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    item.$2,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: LumoraTokens.fontFamily,
                      fontSize: 12,
                      fontWeight: selectedValue == item.$1
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: selectedValue == item.$1
                          ? LumoraTokens.champagneGold
                          : LumoraTokens.mutedGrey,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class LumoraPremiumSlider extends StatelessWidget {
  const LumoraPremiumSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.formatValue,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final String Function(double)? formatValue;

  @override
  Widget build(BuildContext context) {
    final text = formatValue != null
        ? formatValue!(value)
        : (max >= 1000 ? value.round().toString() : value.toStringAsFixed(2));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(label, style: LumoraTokens.label),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ),
          Container(
            width: 54,
            alignment: Alignment.centerRight,
            child: Text(text, style: LumoraTokens.telemetryValue),
          ),
        ],
      ),
    );
  }
}

class LumoraRecordingIndicator extends StatefulWidget {
  const LumoraRecordingIndicator({
    super.key,
    required this.secondsListenable,
    required this.specLabel,
    this.isDangerBadge = false,
    this.trailing,
  });

  final ValueNotifier<int> secondsListenable;
  final String specLabel;
  final bool isDangerBadge;
  final Widget? trailing;

  @override
  State<LumoraRecordingIndicator> createState() =>
      _LumoraRecordingIndicatorState();
}

class _LumoraRecordingIndicatorState extends State<LumoraRecordingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  String _format(int total) {
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return LumoraGlassPanel(
      color: LumoraTokens.glassDark,
      borderColor: LumoraTokens.crimsonBorder,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_blink),
            child: const Icon(
              Icons.fiber_manual_record,
              color: LumoraTokens.error,
              size: 11,
            ),
          ),
          const SizedBox(width: 6),
          ValueListenableBuilder<int>(
            valueListenable: widget.secondsListenable,
            builder: (_, sec, _) => Text(
              _format(sec),
              style: LumoraTokens.telemetryValue.copyWith(fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            widget.specLabel,
            style: LumoraTokens.telemetryLabel.copyWith(
              color: widget.isDangerBadge
                  ? LumoraTokens.error
                  : LumoraTokens.champagneGold,
            ),
          ),
          if (widget.trailing != null) ...[
            const SizedBox(width: 8),
            widget.trailing!,
          ],
        ],
      ),
    );
  }
}

class LumoraBeforeAfterSlider extends StatefulWidget {
  const LumoraBeforeAfterSlider({
    super.key,
    required this.before,
    required this.after,
  });

  final Widget before;
  final Widget after;

  @override
  State<LumoraBeforeAfterSlider> createState() =>
      _LumoraBeforeAfterSliderState();
}

class _LumoraBeforeAfterSliderState extends State<LumoraBeforeAfterSlider> {
  double _split = 0.5;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final dividerX = (w * _split).clamp(24.0, (w - 24.0).clamp(24.0, w));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) {
            if (w <= 0) return;
            setState(() {
              _split = (_split + d.delta.dx / w).clamp(0.05, 0.95);
            });
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.after,
              ClipRect(
                clipper: _LeftSplitClipper(dividerX),
                child: widget.before,
              ),
              Positioned(
                left: dividerX - 1,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 2,
                  color: LumoraTokens.champagneGold,
                ),
              ),
              Positioned(
                left: dividerX - 15,
                top: h * 0.5 - 15,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: LumoraTokens.obsidianBlack,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: LumoraTokens.champagneGold,
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.compare_arrows_rounded,
                    size: 16,
                    color: LumoraTokens.champagneGold,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper(this.width);
  final double width;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, width, size.height);

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) =>
      oldClipper.width != width;
}
