import 'package:flutter/material.dart';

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
