import 'package:dating_app/theme/app_typography.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/ethereal_drift_tokens.dart';

import 'glass_widgets.dart';

class GradientBackground extends StatelessWidget {
  final List<Color> colors;
  final Widget child;

  const GradientBackground({
    super.key,
    required this.colors,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => DreamyBackground(child: child);
}

class DecorativeBackground extends StatelessWidget {
  final Color primaryColor;
  final Color secondaryColor;

  const DecorativeBackground({
    super.key,
    required this.primaryColor,
    required this.secondaryColor,
  });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// ── Ethereal Drift glassmorphism helpers ────────────────────────────

/// Frosted glass panel: 60% white + 20px backdrop blur + thin white border.
/// Use for floating navigation, header chips, bento cards.
class DriftGlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final double blurSigma;
  final Color? fill;
  final Border? border;
  final List<BoxShadow>? boxShadow;

  const DriftGlassPanel({
    super.key,
    required this.child,
    this.padding,
    this.radius = kDriftRadiusDefault,
    this.blurSigma = 20,
    this.fill,
    this.border,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final container = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? (kIsWeb ? tokens.glassFill.withValues(alpha: 0.88) : tokens.glassFill),
        borderRadius: BorderRadius.circular(radius),
        border:
            border ??
            Border.all(
              color: tokens.outlineVariant.withValues(alpha: 0.4),
              width: 1,
            ),
        boxShadow: boxShadow,
      ),
      child: child,
    );

    if (kIsWeb) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: container,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: container,
      ),
    );
  }
}

/// Pill-shaped CTA button with the sky-blue gradient + ambient shadow.
class DriftGlassButton extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;
  final bool filled;
  final double height;
  final EdgeInsetsGeometry padding;

  const DriftGlassButton({
    super.key,
    required this.onTap,
    required this.child,
    this.filled = true,
    this.height = 56,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final shape = BorderRadius.circular(kDriftRadiusFull);
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.96,
      child: ClipRRect(
        borderRadius: shape,
        child: Container(
          height: height,
          padding: padding,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: shape,
            gradient: filled
                ? LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    colors: [tokens.primaryContainer, tokens.primaryFixedDim],
                  )
                : null,
            color: filled ? null : tokens.glassFill,
            border: filled
                ? null
                : Border.all(
                    color: tokens.outlineVariant.withValues(alpha: 0.5),
                    width: 1,
                  ),
            boxShadow: [
              BoxShadow(
                color: tokens.warmShadow,
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: DefaultTextStyle(
            style: TextStyle(
              color: filled ? tokens.onPrimaryContainer : tokens.primary,
              fontSize: AppFontSize.large,
              fontWeight: FontWeight.w600,
            ),
            child: IconTheme(
              data: IconThemeData(
                color: filled ? tokens.onPrimaryContainer : tokens.primary,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A circular glass action button (close / star / favorite-sized).
class DriftGlassCircleButton extends StatelessWidget {
  final VoidCallback? onTap;
  final IconData icon;
  final double size;
  final bool filled;
  final Color? iconColor;

  const DriftGlassCircleButton({
    super.key,
    required this.onTap,
    required this.icon,
    this.size = 64,
    this.filled = false,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.9,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: filled
              ? LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [tokens.primaryContainer, tokens.primaryFixedDim],
                )
              : null,
          color: filled ? null : tokens.glassFill,
          border: filled
              ? null
              : Border.all(
                  color: tokens.outlineVariant.withValues(alpha: 0.5),
                  width: 1,
                ),
          boxShadow: [
            BoxShadow(
              color: filled ? tokens.warmShadowStrong : tokens.warmShadow,
              blurRadius: 50,
              offset: const Offset(0, 20),
            ),
          ],
        ),
        child: Icon(
          icon,
          size: size * 0.5,
          color:
              iconColor ??
              (filled ? tokens.onPrimaryContainer : tokens.onSurface),
        ),
      ),
    );
  }
}

/// A pill-shaped glass chip (location / interest / trait tag).
class DriftGlassChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool filled;

  const DriftGlassChip(this.label, {super.key, this.icon, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kDriftRadiusFull),
        color: filled ? tokens.primaryContainer : tokens.glassFill,
        border: Border.all(
          color: filled
              ? Colors.transparent
              : tokens.outlineVariant.withValues(alpha: 0.5),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 14,
              color: filled ? tokens.onPrimaryContainer : tokens.onSurface,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: filled ? tokens.onPrimaryContainer : tokens.onSurface,
              fontSize: AppFontSize.small,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Top-to-bottom sky-blue gradient fade used to make text readable over bleed photos.
class DriftGradientFade extends StatelessWidget {
  final Widget child;
  final Alignment begin;
  final Alignment end;
  final List<double> stops;

  const DriftGradientFade({
    super.key,
    required this.child,
    this.begin = Alignment.bottomCenter,
    this.end = Alignment.topCenter,
    this.stops = const [0.0, 0.4, 1.0],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: begin,
          end: end,
          colors: [
            kDriftPrimary.withValues(alpha: 0.9),
            kDriftPrimary.withValues(alpha: 0.4),
            Colors.transparent,
          ],
          stops: stops,
        ),
      ),
      child: child,
    );
  }
}

/// Tonal-diffusion card for solid backgrounds (NOT over photos).
/// Uses surface-container-lowest on surface-container-low for natural "lift",
/// a 1px outline-variant border, and an ambient sky-blue shadow.
/// This is the Ethereal Drift equivalent of GlassCard for regular cards.
class DriftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color? fill;
  final Border? border;
  final List<BoxShadow>? boxShadow;
  final VoidCallback? onTap;
  final double pressedScale;

  const DriftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = kDriftRadiusLg,
    this.fill,
    this.border,
    this.boxShadow,
    this.onTap,
    this.pressedScale = 0.97,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? tokens.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(radius),
        border:
            border ??
            Border.all(
              color: tokens.outlineVariant.withValues(alpha: 0.5),
              width: 1,
            ),
        boxShadow:
            boxShadow ??
            [
              BoxShadow(
                color: tokens.warmShadow,
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
      ),
      child: child,
    );
    if (onTap == null) return card;
    return PressableScale(
      onTap: onTap,
      pressedScale: pressedScale,
      child: card,
    );
  }
}

/// Tonal-diffusion list tile row for use inside DriftCard lists.
/// Uses surface-container-low fill with outline-variant ghost border.
class DriftTile extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isLast;

  const DriftTile({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.98,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: tokens.surfaceContainerLow,
          borderRadius: BorderRadius.circular(kDriftRadiusDefault),
          border: Border.all(
            color: tokens.outlineVariant.withValues(alpha: 0.3),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: tokens.onSurface,
                      fontSize: AppFontSize.medium,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: tokens.onSurfaceVariant,
                      fontSize: AppFontSize.medium,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// Pill-shaped interest chip with sky-blue border (mockup Interests style).
class DriftInterestChip extends StatelessWidget {
  final String label;
  final bool alternate;

  const DriftInterestChip(this.label, {super.key, this.alternate = false});

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kDriftRadiusFull),
        color: alternate
            ? tokens.surfaceContainerLow
            : tokens.surfaceContainerLowest,
        border: Border.all(color: tokens.outlineVariant, width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: tokens.onSurface,
          fontSize: AppFontSize.small,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
