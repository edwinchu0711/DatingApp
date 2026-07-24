import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../services/matchmaking_api_service.dart';
import '../theme/app_theme.dart';
import '../theme/ethereal_drift_tokens.dart';

class DreamyColors {
  static const kBackground = Color(0xFF0D0D0D);
  static const kSurface = Color(0xFF141414);
  static const kSurface2 = Color(0xFF1A1A1A);
  static const kBrand = Color(0xFFFFF9A6);
  static const kTextPrimary = Color(0xFFFFFFFF);
  static const kTextDark = Color(0xFF0D0D0D);
  static const kBubbleUser = Color(0xFFE8E8E8);
  static const kBubbleAI = Color(0xFF1E1E1E);

  static const kLightBackground = Color(0xFFFFFFFF);
  static const kLightSurface = Color(0xFFF5F5F5);
  static const kLightSurface2 = Color(0xFFEFEFEF);
  static const kLightBrand = Color(0xFFFFF9A6);
  static const kLightTextPrimary = Color(0xFF0D0D0D);
  static const kLightTextSub = Color(0x800D0D0D);
  static const kLightBubbleAI = Color(0xFFFFF9A6);
  static const kLightBubbleUser = Color(0xFF1A1A1A);

  static const kNightBlueBackground = Color(0xFF0D1117);
  static const kNightBlueSurface = Color(0xFF161B22);
  static const kNightBlueSurface2 = Color(0xFF21262D);
  static const kNightBluePrimary = Color(0xFF58A6FF);
  static const kNightBlueSecondary = Color(0xFF238636);
  static const kNightBlueTextPrimary = Color(0xFFC9D1D9);
  static const kNightBlueTextSecondary = Color(0xFF8B949E);
  static const kNightBlueBorder = Color(0xFF30363D);
  static const kNightBlueBubbleUser = Color(0xFF1F6FEB);
  static const kNightBlueBubbleAI = Color(0xFF21262D);

  static const kRetroBackground = Color(0xFFFFF8F0);
  static const kRetroSurface = Color(0xFFFFFDF9);
  static const kRetroSurface2 = Color(0xFFFFEFE2);
  static const kRetroPeach = Color(0xFFE89567);
  static const kRetroMint = Color(0xFF4CC8A5);
  static const kRetroTextPrimary = Color(0xFF55433A);
  static const kRetroTextSecondary = Color(0xFF9C7F70);
  static const kRetroBorder = Color(0xFFE7C7B3);
  static const kRetroBubbleUser = Color(0xFFE89567);
  static const kRetroBubbleAI = Color(0xFFFFFCF8);

  // ── Pixel SNES (pixel-style-guide.md) ─────────────────────────────
  static const kPixelBackground = Color(0xFFF7EBDD);
  static const kPixelSurface = Color(0xFFFDF6ED);
  static const kPixelSurface2 = Color(0xFFF2C9A0);
  static const kPixelPrimary = Color(0xFFE8935C);
  static const kPixelPrimaryDark = Color(0xFFC97A45);
  static const kPixelTextPrimary = Color(0xFF4A3B32);
  static const kPixelTextSecondary = Color(0xFFA99184);
  static const kPixelBorder = Color(0xFF4A3B32);
  static const kPixelBubbleUser = Color(0xFFE8935C);
  static const kPixelBubbleAI = Color(0xFFFDF6ED);

  static const midnight = kLightBackground;
  static const midnight2 = kLightSurface;
  static const indigo = kLightSurface2;
  static const deepPurple = kLightSurface2;
  static const primary = kLightBrand;
  static const primaryDark = kLightBrand;
  static const accent = kLightBrand;
  static const hotPink = kLightBrand;
  static const cyan = kLightBrand;
  static const textPrimary = kLightTextPrimary;
  static const textSecondary = kLightTextSub;
  static const textMuted = Color(0x610D0D0D);

  static const brandShadow = BoxShadow(
    color: Color(0x1A000000),
    blurRadius: 6,
    offset: Offset(0, 2),
  );

  static bool isRetro(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kRetroPeach;

  static bool isPixelSnes(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kPixelPrimary;

  /// True when the Otter (Ethereal Drift) theme is in light mode. Resolves
  /// via the current [Theme]'s brightness so it reacts to the in-app
  /// dark-mode toggle without rebuilding widgets that capture `kDrift*`.
  static bool isOtterLight(BuildContext context) =>
      isEtherealDrift(context) &&
      Theme.of(context).brightness == Brightness.light;

  static bool isLight(BuildContext context) =>
      !isRetro(context) &&
      !isPixelSnes(context) &&
      !isEtherealDrift(context) &&
      Theme.of(context).brightness == Brightness.light;

  static bool isNightBlue(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kNightBluePrimary;

  static bool isEtherealDrift(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kDriftPrimary;

  static Color background(BuildContext context) => isPixelSnes(context)
      ? kPixelBackground
      : isRetro(context)
      ? kRetroBackground
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftBackgroundLight
            : kDriftBackground)
      : isLight(context)
      ? kLightBackground
      : isNightBlue(context)
      ? kNightBlueBackground
      : kBackground;

  static Color surface(BuildContext context) => isPixelSnes(context)
      ? kPixelSurface
      : isRetro(context)
      ? kRetroSurface
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceLight
            : kDriftSurface)
      : isLight(context)
      ? kLightSurface
      : isNightBlue(context)
      ? kNightBlueSurface
      : kSurface;

  static Color surface2(BuildContext context) => isPixelSnes(context)
      ? kPixelSurface2
      : isRetro(context)
      ? kRetroSurface2
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceContainerLight
            : kDriftSurfaceContainer)
      : isLight(context)
      ? kLightSurface2
      : isNightBlue(context)
      ? kNightBlueSurface2
      : kSurface2;

  static Color brand(BuildContext context) => isPixelSnes(context)
      ? kPixelPrimary
      : isRetro(context)
      ? kRetroPeach
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryLight
            : kDriftPrimary)
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color textPrimaryColor(BuildContext context) => isPixelSnes(context)
      ? kPixelTextPrimary
      : isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceLight
            : kDriftOnSurface)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color textSubColor(BuildContext context) => isPixelSnes(context)
      ? kPixelTextSecondary
      : isRetro(context)
      ? kRetroTextSecondary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceVariantLight
            : kDriftOnSurfaceVariant)
      : isLight(context)
      ? kLightTextSub
      : isNightBlue(context)
      ? kNightBlueTextSecondary
      : kTextPrimary.withValues(alpha: 0.72);

  static Color bubbleAI(BuildContext context) => isPixelSnes(context)
      ? kPixelBubbleAI
      : isRetro(context)
      ? kRetroBubbleAI
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceContainerLight
            : kDriftSurfaceContainer)
      : isLight(context)
      ? kLightBubbleAI
      : isNightBlue(context)
      ? kNightBlueBubbleAI
      : kBubbleAI;

  static Color bubbleUser(BuildContext context) => isPixelSnes(context)
      ? kPixelBubbleUser
      : isRetro(context)
      ? kRetroBubbleUser
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : isLight(context)
      ? kLightBubbleUser
      : isNightBlue(context)
      ? kNightBlueBubbleUser
      : kBubbleUser;

  static Color userBubbleText(BuildContext context) => isPixelSnes(context)
      ? kPixelTextPrimary
      : isRetro(context)
      ? Colors.white
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : isLight(context) || isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color aiBubbleText(BuildContext context) => isPixelSnes(context)
      ? kPixelTextPrimary
      : isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceLight
            : kDriftOnSurface)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color avatarFill(BuildContext context) => isPixelSnes(context)
      ? kPixelPrimary
      : isRetro(context)
      ? kRetroPeach
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color avatarIcon(BuildContext context) => isPixelSnes(context)
      ? kPixelTextPrimary
      : isRetro(context)
      ? Colors.white
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color border(BuildContext context) => isPixelSnes(context)
      ? kPixelBorder
      : isRetro(context)
      ? kRetroBorder
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOutlineVariantLight
            : kDriftOutlineVariant)
      : isNightBlue(context)
      ? kNightBlueBorder
      : textPrimaryColor(
          context,
        ).withValues(alpha: isLight(context) ? 0.12 : 0.07);

  /// Otter primary container (user bubble / filled accents), brightness-aware.
  static Color primaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : brand(context);

  /// Otter tertiary (Coral Heart — likes / matches), brightness-aware.
  static Color tertiary(BuildContext context) => isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryLight
            : kDriftTertiary)
      : brand(context);

  /// Otter tertiary container, brightness-aware.
  static Color tertiaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryContainerLight
            : kDriftTertiaryContainer)
      : brand(context);

  /// Otter primary fixed dim, brightness-aware.
  static Color primaryFixedDim(BuildContext context) => isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryFixedDimLight
            : kDriftPrimaryFixedDim)
      : brand(context);

  /// Otter tertiary fixed dim, brightness-aware.
  static Color tertiaryFixedDim(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryFixedDimLight
            : kDriftTertiaryFixedDim)
      : brand(context);

  /// Otter on-primary-container (text on filled primary surfaces), brightness-aware.
  static Color onPrimaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : Colors.white;

  static Color brandForeground(BuildContext context) => isPixelSnes(context)
      ? kPixelTextPrimary
      : isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryLight
            : kDriftOnPrimary)
      : isNightBlue(context)
      ? Colors.white
      : isLight(context)
      ? kLightTextPrimary
      : kTextDark;

  static List<BoxShadow> cardShadow(BuildContext context) {
    if (isPixelSnes(context) ||
        !isLight(context) && !isEtherealDrift(context)) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
        ),
      ];
    }
    if (isEtherealDrift(context)) {
      return [
        BoxShadow(
          color: OtterTokens.of(context).warmShadow,
          blurRadius: 30,
          offset: const Offset(0, 10),
        ),
      ];
    }
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.06),
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
    ];
  }

  static List<BoxShadow> brandShadowFor(BuildContext context) {
    if (isPixelSnes(context) ||
        (!isLight(context) && !isEtherealDrift(context))) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
        ),
      ];
    }
    if (isEtherealDrift(context)) {
      return [
        BoxShadow(
          color: OtterTokens.of(context).warmShadow,
          blurRadius: 30,
          offset: const Offset(0, 10),
        ),
      ];
    }
    return const [brandShadow];
  }
}

class DreamyBackground extends StatefulWidget {
  final Widget child;
  final bool includeWave;
  final bool topBlur;
  final EdgeInsetsGeometry? padding;
  final String? imageAsset;
  final double? imageOpacity;

  const DreamyBackground({
    super.key,
    required this.child,
    this.includeWave = true,
    this.topBlur = true,
    this.padding,
    this.imageAsset,
    this.imageOpacity,
  });

  @override
  State<DreamyBackground> createState() => _DreamyBackgroundState();
}

class _DreamyBackgroundState extends State<DreamyBackground> {
  @override
  Widget build(BuildContext context) {
    // Otter (Ethereal Drift): watercolor river background in BOTH modes,
    // with a tinted overlay so the illustration stays visible but content
    // remains legible. Light mode uses a warm cream overlay; dark mode
    // uses a Midnight Navy overlay so the same painting becomes a night
    // scene. The toggle is read from ThemeProvider via Theme.brightness,
    // so this widget rebuilds automatically when the user flips the
    // in-app dark-mode switch.
    if (DreamyColors.isEtherealDrift(context)) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final double defaultOverlayAlpha = isDark ? 0.80 : 0.79;
      final double overlayAlpha = widget.imageOpacity != null
          ? (1.0 - widget.imageOpacity!).clamp(0.0, 1.0)
          : defaultOverlayAlpha;
      final Color overlay =
          (isDark ? const Color(0xFF0E131F) : const Color(0xFFFFF8F0))
              .withValues(alpha: overlayAlpha);
      return Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: AssetImage(widget.imageAsset ?? kOtterBackgroundAsset),
            fit: BoxFit.cover,
            colorFilter: ColorFilter.mode(overlay, BlendMode.srcOver),
          ),
        ),
        child: Padding(
          padding: widget.padding ?? EdgeInsets.zero,
          child: widget.child,
        ),
      );
    }
    final painter = DreamyColors.isPixelSnes(context)
        ? _PixelSnesPainter()
        : DreamyColors.isRetro(context)
        ? _RetroDotPainter()
        : null;
    return Container(
      color: DreamyColors.background(context),
      child: CustomPaint(
        painter: painter,
        child: Padding(
          padding: widget.padding ?? EdgeInsets.zero,
          child: widget.child,
        ),
      ),
    );
  }
}

class _RetroDotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = DreamyColors.kRetroPeach.withValues(alpha: 0.48);
    const spacing = 18.0;
    for (var y = spacing / 2; y < size.height; y += spacing) {
      for (var x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 0.8, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RetroDotPainter oldDelegate) => false;
}

// 16-bit pixel grid background: 8px grid lines, subtle, no anti-aliasing.
class _PixelSnesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = DreamyColors.kPixelBorder.withValues(alpha: 0.05)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    const grid = 8.0;
    for (var x = 0.0; x < size.width; x += grid) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += grid) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PixelSnesPainter oldDelegate) => false;
}

class DreamyWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    return;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double opacity;
  final VoidCallback? onTap;
  final Border? border;
  final Color? color;
  final List<BoxShadow>? boxShadow;
  final bool blur;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 24,
    this.opacity = 0.052,
    this.onTap,
    this.border,
    this.color,
    this.boxShadow,
    this.blur = false,
  });

  @override
  Widget build(BuildContext context) {
    final isPixel = DreamyColors.isPixelSnes(context);
    final effectiveRadius = isPixel
        ? 0.0
        : DreamyColors.isRetro(context)
        ? math.min(radius, 10.0)
        : radius;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? DreamyColors.surface(context),
        borderRadius: BorderRadius.circular(effectiveRadius),
        border:
            border ??
            Border.all(
              color: DreamyColors.border(context),
              width: isPixel ? 2 : 1,
            ),
        boxShadow: boxShadow ?? DreamyColors.cardShadow(context),
      ),
      child: child,
    );

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(effectiveRadius),
      child: blur && !isPixel
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: content,
            )
          : content,
    );

    if (onTap == null) return card;
    return PressableScale(onTap: onTap, pressedScale: 0.97, child: card);
  }
}

class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;

  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
    this.borderRadius,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _pressed = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _pressed = false);
              widget.onTap?.call();
            },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class GlowButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final bool outlined;
  final double height;
  final double radius;
  final EdgeInsetsGeometry padding;
  final IconData? icon;

  const GlowButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.outlined = false,
    this.height = 54,
    this.radius = 20,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isPixel = DreamyColors.isPixelSnes(context);
    final effectiveRadius = isPixel
        ? 0.0
        : DreamyColors.isRetro(context)
        ? math.min(radius, 8.0)
        : radius;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, color: DreamyColors.brandForeground(context), size: 19),
          const SizedBox(width: 8),
        ],
        Flexible(child: child),
      ],
    );

    return PressableScale(
      onTap: onPressed,
      pressedScale: 0.96,
      child: Container(
        height: height,
        padding: padding,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(effectiveRadius),
          color: outlined ? Colors.transparent : DreamyColors.brand(context),
          border: Border.all(
            color: isPixel
                ? DreamyColors.border(context)
                : outlined
                ? DreamyColors.textPrimaryColor(context).withValues(
                    alpha: DreamyColors.isLight(context) ? 0.30 : 0.40,
                  )
                : DreamyColors.brand(context),
            width: isPixel ? 2 : 1,
          ),
          boxShadow: outlined ? null : DreamyColors.brandShadowFor(context),
        ),
        child: DefaultTextStyle(
          style: TextStyle(
            color: outlined
                ? DreamyColors.textPrimaryColor(context)
                : DreamyColors.brandForeground(context),
            fontSize: 15,
            fontWeight: outlined ? FontWeight.w400 : FontWeight.w500,
          ),
          child: IconTheme(
            data: IconThemeData(
              color: outlined
                  ? DreamyColors.textPrimaryColor(context)
                  : DreamyColors.brandForeground(context),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

class GlassInput extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData prefixIcon;
  final IconData? suffixIcon;
  final bool obscureText;
  final VoidCallback? onSuffixTap;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final int? maxLines;
  final int? maxLength;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;

  const GlassInput({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    required this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.onSuffixTap,
    this.keyboardType,
    this.validator,
    this.focusNode,
    this.maxLines = 1,
    this.maxLength,
    this.enabled = true,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      validator: validator,
      focusNode: focusNode,
      maxLines: maxLines,
      maxLength: maxLength,
      enabled: enabled,
      onFieldSubmitted: onSubmitted,
      cursorColor: DreamyColors.textPrimaryColor(context),
      style: TextStyle(
        color: DreamyColors.textPrimaryColor(context),
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterStyle: TextStyle(color: DreamyColors.textSubColor(context)),
        prefixIcon: Icon(prefixIcon),
        suffixIcon: suffixIcon == null
            ? null
            : IconButton(onPressed: onSuffixTap, icon: Icon(suffixIcon)),
      ),
    );
  }
}

class AnimatedInputField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData prefixIcon;
  final IconData? suffixIcon;
  final bool obscureText;
  final VoidCallback? onSuffixTap;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final int? maxLines;
  final int? maxLength;

  const AnimatedInputField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    required this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.onSuffixTap,
    this.keyboardType,
    this.validator,
    this.focusNode,
    this.maxLines = 1,
    this.maxLength,
  });

  @override
  Widget build(BuildContext context) {
    return GlassInput(
      controller: controller,
      label: label,
      hint: hint,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      obscureText: obscureText,
      onSuffixTap: onSuffixTap,
      keyboardType: keyboardType,
      validator: validator,
      focusNode: focusNode,
      maxLines: maxLines,
      maxLength: maxLength,
    );
  }
}

class FloatingNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<FloatingNavItem> items;

  const FloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final isRetro = DreamyColors.isRetro(context);
    final isPixel = DreamyColors.isPixelSnes(context);
    final isDrift = DreamyColors.isEtherealDrift(context);
    final themeProvider = Provider.of<ThemeProvider>(context);
    final enableLiquidGlass = themeProvider.enableLiquidGlass;

    // Ethereal Drift: floating liquid glass pill navbar.
    if (isDrift) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: AdaptiveGlass(
          quality: GlassQuality.premium,
          shape: const LiquidRoundedSuperellipse(borderRadius: 26),
          settings: LiquidGlassSettings(
            blur: 1,
            glassColor: Colors.white.withValues(alpha: 0.4),
            refractiveIndex: 1.06,
            thickness: 40,
            chromaticAberration: 0.02,
            lightIntensity: 0.6,
            specularSharpness: GlassSpecularSharpness.sharp,
            shadow: [
              BoxShadow(
                color: OtterTokens.of(context).warmShadowStrong,
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
              BoxShadow(
                color: Colors.white.withValues(alpha: 0.6),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
            visibility: 1,
          ),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.6),
                width: 1.5,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth;
                final tabWidth = totalWidth / items.length;
                final tokens = OtterTokens.of(context);

                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutBack,
                      left: selectedIndex * tabWidth,
                      width: tabWidth,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          color: tokens.primaryContainer.withValues(alpha: 0.8),
                          boxShadow: [
                            BoxShadow(
                              color: tokens.primaryContainer.withValues(
                                alpha: 0.35,
                              ),
                              blurRadius: 12,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: List.generate(items.length, (index) {
                        final item = items[index];
                        final active = selectedIndex == index;
                        return Expanded(
                          child: PressableScale(
                            onTap: () => onSelected(index),
                            pressedScale: 0.92,
                            child: Container(
                              height: 42,
                              color: Colors.transparent,
                              child: Center(
                                child: Tooltip(
                                  message: item.label,
                                  child: Icon(
                                    active ? item.activeIcon : item.icon,
                                    color: active
                                        ? tokens.onPrimaryContainer
                                        : tokens.onSurfaceVariant,
                                    size: 24,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    // pixelSnes never uses liquid glass — hard-edged solid style.
    if (!enableLiquidGlass || isPixel) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: isPixel
                ? DreamyColors.kPixelSurface2
                : DreamyColors.isLight(context)
                ? Colors.white.withValues(alpha: 0.95)
                : DreamyColors.surface2(context).withValues(
                    alpha: DreamyColors.isNightBlue(context) ? 0.96 : 0.88,
                  ),
            borderRadius: BorderRadius.circular(
              isPixel ? 0 : (isRetro ? 10 : 24),
            ),
            border: Border.all(
              color: isPixel
                  ? DreamyColors.border(context)
                  : isRetro || DreamyColors.isNightBlue(context)
                  ? DreamyColors.border(context)
                  : DreamyColors.textPrimaryColor(context).withValues(
                      alpha: DreamyColors.isLight(context) ? 0.08 : 0.10,
                    ),
              width: isPixel ? 2 : 1,
            ),
            boxShadow: isPixel || DreamyColors.isLight(context)
                ? (isPixel
                      ? const [
                          BoxShadow(color: Colors.transparent, blurRadius: 0),
                        ]
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 20,
                            offset: const Offset(0, 4),
                          ),
                        ])
                : const [BoxShadow(color: Colors.transparent, blurRadius: 0)],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(items.length, (index) {
              final item = items[index];
              final active = selectedIndex == index;
              return Expanded(
                child: PressableScale(
                  onTap: () => onSelected(index),
                  pressedScale: 0.94,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: isPixel ? Curves.linear : Curves.easeOutBack,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        isPixel ? 0 : (isRetro ? 7 : 18),
                      ),
                      color: active
                          ? DreamyColors.brand(context).withValues(
                              alpha: isPixel
                                  ? 1.0
                                  : isRetro
                                  ? 0.18
                                  : DreamyColors.isLight(context)
                                  ? 0.9
                                  : DreamyColors.isNightBlue(context)
                                  ? 0.16
                                  : 0.16,
                            )
                          : Colors.transparent,
                      border: active && isPixel
                          ? Border.all(
                              color: DreamyColors.border(context),
                              width: 2,
                            )
                          : null,
                      boxShadow:
                          active && !isPixel && DreamyColors.isLight(context)
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 4,
                              ),
                            ]
                          : null,
                    ),
                    child: Tooltip(
                      message: item.label,
                      child: Icon(
                        active ? item.activeIcon : item.icon,
                        color: active
                            ? (isPixel
                                  ? DreamyColors.kPixelTextPrimary
                                  : DreamyColors.isLight(context)
                                  ? DreamyColors.kLightTextPrimary
                                  : DreamyColors.brand(context))
                            : DreamyColors.textSubColor(context).withValues(
                                alpha: DreamyColors.isLight(context)
                                    ? 0.55
                                    : 0.7,
                              ),
                        size: 24,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      );
    }

    final borderRadiusVal = isRetro ? 10.0 : 24.0;
    final Color glassBgColor;
    if (DreamyColors.isLight(context)) {
      glassBgColor = Colors.white.withValues(alpha: 0.15);
    } else if (DreamyColors.isNightBlue(context)) {
      glassBgColor = DreamyColors.surface2(context).withValues(alpha: 0.25);
    } else if (isRetro) {
      glassBgColor = DreamyColors.surface2(context).withValues(alpha: 0.35);
    } else {
      glassBgColor = DreamyColors.surface2(context).withValues(alpha: 0.10);
    }

    final Border glassBorder = Border.all(
      color: isRetro || DreamyColors.isNightBlue(context)
          ? DreamyColors.border(context).withValues(alpha: 0.6)
          : DreamyColors.textPrimaryColor(
              context,
            ).withValues(alpha: DreamyColors.isLight(context) ? 0.18 : 0.15),
      width: 1.0,
    );

    final List<BoxShadow> glassShadows = DreamyColors.isLight(context)
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: DreamyColors.brand(context).withValues(alpha: 0.05),
              blurRadius: 16,
              offset: const Offset(0, -2),
            ),
          ]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.03),
              blurRadius: 1,
              offset: const Offset(0, -1),
            ),
          ];

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: AdaptiveGlass(
        quality: GlassQuality.premium,
        shape: LiquidRoundedSuperellipse(borderRadius: borderRadiusVal),
        settings: LiquidGlassSettings(
          blur: 1,
          glassColor: glassBgColor,
          refractiveIndex: 1.05, // 調整此數值以控制背景放大的程度（折射率，例如 1.2 ~ 1.5）
          thickness: 45, // 調整此數值以控制厚度感（這也會增強折射放大效果）
          chromaticAberration: 0.02,
          lightIntensity: 0.5,
          specularSharpness: GlassSpecularSharpness.sharp,
          shadow: glassShadows,
          visibility: 1,
        ),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: glassBorder,
            borderRadius: BorderRadius.circular(borderRadiusVal),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = constraints.maxWidth;
              final tabWidth = totalWidth / items.length;

              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutBack,
                    left: selectedIndex * tabWidth,
                    width: tabWidth,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(isRetro ? 7 : 18),
                        color: DreamyColors.brand(context).withValues(
                          alpha: isRetro
                              ? 0.18
                              : DreamyColors.isLight(context)
                              ? 0.22
                              : 0.15,
                        ),
                        border: Border.all(
                          color: DreamyColors.brand(
                            context,
                          ).withValues(alpha: isRetro ? 0.4 : 0.25),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: DreamyColors.brand(context).withValues(
                              alpha: DreamyColors.isLight(context)
                                  ? 0.08
                                  : 0.18,
                            ),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: List.generate(items.length, (index) {
                      final item = items[index];
                      final active = selectedIndex == index;
                      return Expanded(
                        child: PressableScale(
                          onTap: () => onSelected(index),
                          pressedScale: 0.94,
                          child: Container(
                            height: 42,
                            color: Colors.transparent,
                            child: Center(
                              child: Tooltip(
                                message: item.label,
                                child: Icon(
                                  active ? item.activeIcon : item.icon,
                                  color: active
                                      ? (DreamyColors.isLight(context)
                                            ? DreamyColors.kLightTextPrimary
                                            : DreamyColors.brand(context))
                                      : DreamyColors.textSubColor(
                                          context,
                                        ).withValues(
                                          alpha: DreamyColors.isLight(context)
                                              ? 0.55
                                              : 0.7,
                                        ),
                                  size: 24,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class FloatingNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const FloatingNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

class GlowAvatar extends StatelessWidget {
  final double size;
  final ImageProvider? image;
  final IconData fallbackIcon;
  final Widget? child;
  final Color glowColor;

  /// When true (default), AI/spirit/bot/user avatars fall back to the A-Yue
  /// otter mascot PNG under the Otter theme instead of a generic icon.
  final bool useOtterMascot;

  /// When false, disables circular clipping so otter/character illustrations aren't cut off.
  final bool? clipCircle;

  const GlowAvatar({
    super.key,
    this.size = 56,
    this.image,
    this.fallbackIcon = Icons.person,
    this.child,
    this.glowColor = DreamyColors.primary,
    this.useOtterMascot = true,
    this.clipCircle,
  });

  // AI / mediator / spirit-guide / user fallback icons that should be replaced by the
  // otter mascot in the Otter theme.
  static const _mascotIcons = <IconData>[
    Icons.person,
    Icons.auto_awesome,
    Icons.psychology_alt,
    Icons.dark_mode_rounded,
    Icons.favorite,
  ];

  @override
  Widget build(BuildContext context) {
    final isRetro = DreamyColors.isRetro(context);
    final isPixel = DreamyColors.isPixelSnes(context);
    final isDrift = DreamyColors.isEtherealDrift(context);
    final useMascot =
        useOtterMascot &&
        isDrift &&
        image == null &&
        child == null &&
        _mascotIcons.contains(fallbackIcon);

    final shouldClip = clipCircle ?? !useMascot;

    final content =
        child ??
        (image != null
            ? Image(image: image!, fit: BoxFit.cover)
            : useMascot
            ? Image.asset(
                kOtterMascot1Asset,
                fit: BoxFit.contain,
                width: size,
                height: size,
              )
            : Icon(
                fallbackIcon,
                color: DreamyColors.avatarIcon(context),
                size: size * 0.46,
              ));

    if (useMascot && !shouldClip) {
      return SizedBox(width: size, height: size, child: content);
    }

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: isPixel || isRetro || !shouldClip
            ? BoxShape.rectangle
            : BoxShape.circle,
        borderRadius: isPixel
            ? BorderRadius.circular(0)
            : isRetro
            ? BorderRadius.circular(7)
            : !shouldClip
            ? BorderRadius.circular(12)
            : null,
        border: isPixel
            ? Border.all(color: DreamyColors.border(context), width: 2)
            : isRetro
            ? Border.all(color: DreamyColors.border(context))
            : null,
        color: useMascot
            ? Colors.transparent
            : DreamyColors.avatarFill(context),
        boxShadow: useMascot ? const [] : DreamyColors.brandShadowFor(context),
      ),
      child: shouldClip
          ? ClipRRect(
              borderRadius: isPixel
                  ? BorderRadius.circular(0)
                  : isRetro
                  ? BorderRadius.circular(5)
                  : BorderRadius.circular(size),
              child: Container(
                color: DreamyColors.avatarFill(context),
                child: content,
              ),
            )
          : content,
    );
  }
}

class VibeTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool filled;

  const VibeTag(this.label, {super.key, this.icon, this.filled = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? DreamyColors.brand(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(
          DreamyColors.isPixelSnes(context)
              ? 0
              : DreamyColors.isRetro(context)
              ? 6
              : 999,
        ),
        border: Border.all(
          color: filled
              ? DreamyColors.brand(context)
              : DreamyColors.border(context),
          width: DreamyColors.isPixelSnes(context) ? 2 : 1,
        ),
        boxShadow: filled ? DreamyColors.brandShadowFor(context) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              color: filled
                  ? DreamyColors.brandForeground(context)
                  : DreamyColors.textPrimaryColor(context),
              size: 14,
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: filled
                  ? DreamyColors.brandForeground(context)
                  : DreamyColors.textPrimaryColor(context),
              fontSize: 12,
              fontWeight: filled ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class DreamyEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const DreamyEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GlassCard(
        radius: 28,
        padding: const EdgeInsets.all(26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlowAvatar(
              size: 64,
              fallbackIcon: icon,
              glowColor: DreamyColors.accent,
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              GlowButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class TypingIndicator extends StatefulWidget {
  final String? label;

  const TypingIndicator({super.key, this.label});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

const List<String> loadingLabels = [
  '我們都不是最好的人，卻是彼此之間剛剛好的人',
  '和一個人相遇，就是一種運氣',
  '一生戎馬走了半生，只為遇見一個難能可貴的你',
];

class FlowerBloomLoading extends StatefulWidget {
  const FlowerBloomLoading({super.key});

  @override
  State<FlowerBloomLoading> createState() => _FlowerBloomLoadingState();
}

class _FlowerBloomLoadingState extends State<FlowerBloomLoading>
    with TickerProviderStateMixin {
  late final AnimationController _bloomController;
  late final AnimationController _idleController;
  Timer? _labelTimer;
  int _labelIndex = 0;

  @override
  void initState() {
    super.initState();
    _bloomController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..forward();
    _idleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9666),
    )..repeat();
    _labelTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() => _labelIndex = (_labelIndex + 1) % loadingLabels.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 148,
          height: 168,
          child: AnimatedBuilder(
            animation: Listenable.merge([_bloomController, _idleController]),
            builder: (context, child) {
              return CustomPaint(
                painter: FlowerBloomPainter(
                  bloom: _bloomController.value,
                  idle: _bloomController.isCompleted
                      ? _idleController.value * math.pi * 2
                      : 0,
                  isLight: DreamyColors.isLight(context),
                  isNightBlue: DreamyColors.isNightBlue(context),
                  isPixel: DreamyColors.isPixelSnes(context),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          child: Text(
            loadingLabels[_labelIndex],
            key: ValueKey(_labelIndex),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: DreamyColors.textPrimaryColor(
                context,
              ).withValues(alpha: DreamyColors.isLight(context) ? 0.38 : 0.42),
              fontSize: 12,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w300,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _labelTimer?.cancel();
    _bloomController.dispose();
    _idleController.dispose();
    super.dispose();
  }
}

class FlowerBloomPainter extends CustomPainter {
  final double bloom;
  final double idle;
  final bool isLight;
  final bool isNightBlue;
  final bool isPixel;

  FlowerBloomPainter({
    required this.bloom,
    required this.idle,
    required this.isLight,
    required this.isNightBlue,
    this.isPixel = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.58);
    final stemBase = Offset(size.width / 2, size.height - 8);
    final stemTop = center + const Offset(0, 10);
    final breathe = 1 + math.sin(idle) * 0.012;

    final stemProgress = (bloom / 0.25).clamp(0.0, 1.0);
    final stemPath = Path()
      ..moveTo(stemBase.dx, stemBase.dy)
      ..cubicTo(
        stemBase.dx - 16,
        stemBase.dy - 42,
        stemTop.dx + 18,
        stemTop.dy + 38,
        stemTop.dx,
        stemTop.dy,
      );
    final stemMetric = stemPath.computeMetrics().first;
    final stemPaint = Paint()
      ..color =
          (isPixel
                  ? DreamyColors.kPixelTextSecondary
                  : isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isPixel ? 0.6 : (isLight ? 0.25 : 0.6))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      stemMetric.extractPath(0, stemMetric.length * stemProgress),
      stemPaint,
    );

    _drawLeaf(canvas, center + const Offset(-6, 38), -1, _phase(0.18, 0.32));
    _drawLeaf(canvas, center + const Offset(8, 28), 1, _phase(0.27, 0.41));

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(breathe);
    for (var i = 0; i < 6; i++) {
      final open = Curves.easeInOutCubic.transform(
        ((bloom - 0.18 - i * 0.028) / (0.87 - 0.18)).clamp(0.0, 1.0),
      );
      _drawPetal(canvas, i * (math.pi * 2 / 6), open);
    }

    final centerProgress = Curves.easeOutCubic.transform(_phase(0.80, 0.96));
    final ringPaint = Paint()
      ..color =
          (isPixel
                  ? DreamyColors.kPixelTextPrimary
                  : isLight
                  ? DreamyColors.kLightTextPrimary
                  : Colors.white)
              .withValues(
                alpha:
                    (isPixel ? 0.7 : (isLight ? 0.7 : 0.88)) * centerProgress,
              )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(Offset.zero, 9, ringPaint);
    final dotPaint = Paint()
      ..color =
          (isPixel
                  ? DreamyColors.kPixelPrimary
                  : isLight
                  ? DreamyColors.kLightBrand
                  : isNightBlue
                  ? DreamyColors.kNightBluePrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: centerProgress);
    canvas.drawCircle(Offset.zero, 4.5, dotPaint);
    canvas.restore();
  }

  double _phase(double start, double end) {
    return ((bloom - start) / (end - start)).clamp(0.0, 1.0);
  }

  void _drawLeaf(Canvas canvas, Offset origin, int direction, double progress) {
    if (progress <= 0) return;
    final scale = Curves.easeOutCubic.transform(progress);
    final paint = Paint()
      ..color =
          (isPixel
                  ? DreamyColors.kPixelTextSecondary
                  : isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isPixel ? 0.38 : (isLight ? 0.15 : 0.38))
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale * direction, scale);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(12, -10, 28, -10, 36, 2)
      ..cubicTo(24, 10, 10, 10, 0, 0)
      ..close();
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  void _drawPetal(Canvas canvas, double angle, double openProgress) {
    if (openProgress <= 0) return;
    final w = 20 * (0.05 + 0.95 * openProgress);
    final l = 46 * (0.52 + 0.48 * openProgress);
    final paint = Paint()
      ..color =
          (isPixel
                  ? DreamyColors.kPixelPrimary
                  : isLight
                  ? DreamyColors.kLightBrand
                  : isNightBlue
                  ? DreamyColors.kNightBluePrimary
                  : DreamyColors.kBrand)
              .withValues(
                alpha: isPixel
                    ? 0.55 + 0.45 * openProgress
                    : isLight
                    ? 0.55 + 0.45 * openProgress
                    : 0.28 + 0.72 * openProgress,
              )
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(-w * .55, -l * .18, -w, -l * .46, -w * .55, -l * .73)
      ..cubicTo(-w * .22, -l * .91, -w * .08, -l * .97, 0, -l)
      ..cubicTo(w * .08, -l * .97, w * .22, -l * .91, w * .55, -l * .73)
      ..cubicTo(w, -l * .46, w * .55, -l * .18, 0, 0)
      ..close();
    canvas.save();
    canvas.rotate(angle);
    if (isLight && !isPixel) {
      canvas.drawShadow(path, Colors.black.withValues(alpha: 0.10), 3, false);
    }
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FlowerBloomPainter oldDelegate) {
    return oldDelegate.bloom != bloom ||
        oldDelegate.idle != idle ||
        oldDelegate.isLight != isLight ||
        oldDelegate.isNightBlue != isNightBlue ||
        oldDelegate.isPixel != isPixel;
  }
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final phase = (_controller.value + i * 0.18) % 1;
              final y = math.sin(phase * math.pi * 2) * -4;
              return Transform.translate(offset: Offset(0, y), child: child);
            },
            child: Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: DreamyColors.isPixelSnes(context)
                    ? BoxShape.rectangle
                    : BoxShape.circle,
                color: DreamyColors.isPixelSnes(context)
                    ? DreamyColors.kPixelPrimary
                    : DreamyColors.isLight(context)
                    ? DreamyColors.kLightTextPrimary.withValues(alpha: 0.4)
                    : DreamyColors.brand(context),
              ),
            ),
          ),
        if (widget.label != null) ...[
          const SizedBox(width: 8),
          Text(
            widget.label!,
            style: TextStyle(color: DreamyColors.textSubColor(context)),
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class SparkleEffect extends StatefulWidget {
  final bool active;
  final Widget child;

  const SparkleEffect({super.key, required this.active, required this.child});

  @override
  State<SparkleEffect> createState() => _SparkleEffectState();
}

class _SparkleEffectState extends State<SparkleEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.active) _controller.forward();
  }

  @override
  void didUpdateWidget(covariant SparkleEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _controller.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final v = Curves.easeOutCubic.transform(_controller.value);
              return Opacity(
                opacity: (1 - v).clamp(0, 1).toDouble(),
                child: Transform.scale(
                  scale: 0.7 + v * 1.4,
                  child: Icon(
                    Icons.auto_awesome,
                    color: DreamyColors.textPrimaryColor(context),
                    size: 42,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class MatchRevealCard extends StatelessWidget {
  final MatchCandidate candidate;
  final int index;
  final String? decision;
  final bool isPending;
  final String acceptLabel;
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  const MatchRevealCard({
    super.key,
    required this.candidate,
    required this.index,
    this.decision,
    required this.isPending,
    this.acceptLabel = '發送邀請',
    required this.onDecline,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final tags = candidate.distinctiveTags.isNotEmpty
        ? candidate.distinctiveTags.take(3).toList()
        : [
            candidate.contrastLabel.isNotEmpty
                ? candidate.contrastLabel
                : '深夜共鳴型',
          ];
    final displayName = candidate.displayName.trim();
    final name = displayName.isNotEmpty ? displayName : candidate.userId;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 22, end: 0),
      duration: Duration(milliseconds: 360 + index * 80),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: (1 - value / 22).clamp(0, 1).toDouble(),
          child: Transform.translate(offset: Offset(0, value), child: child),
        );
      },
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.all(18),
        border: Border.all(
          color: DreamyColors.textPrimaryColor(
            context,
          ).withValues(alpha: DreamyColors.isLight(context) ? 0.12 : 0.55),
          width: 1,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const VibeTag('AI 推薦', icon: Icons.auto_awesome, filled: true),
                const Spacer(),
                Icon(
                  Icons.auto_awesome,
                  color: DreamyColors.textPrimaryColor(
                    context,
                  ).withValues(alpha: 0.55),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.map((tag) => VibeTag(tag)).toList(),
            ),
            const SizedBox(height: 18),
            Text(
              '你們的頻率很接近',
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: DreamyColors.isLight(context) ? 0.45 : 1),
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              candidate.recommendationReason.isEmpty
                  ? 'AI 覺得你們可能會聊到忘記時間，從生活節奏到情緒回應都有很自然的接點。'
                  : candidate.recommendationReason,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(
                  context,
                ).withValues(alpha: 0.7),
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            if (decision != null)
              SparkleEffect(
                active: decision!.contains('送出') || decision!.contains('接受'),
                child: VibeTag(
                  decision!,
                  icon: Icons.check_circle,
                  filled: true,
                ),
              )
            else if (isPending)
              const Center(child: TypingIndicator(label: '正在把心意送出去'))
            else
              Row(
                children: [
                  Expanded(
                    child: GlowButton(
                      onPressed: onDecline,
                      outlined: true,
                      child: const Text('婉拒'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlowButton(
                      onPressed: onAccept,
                      child: Text(acceptLabel),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

String dreamyFallbackName(String id, int index) {
  final fallbacks = ['神秘慢熟型', '深夜共鳴型', '行動派陽光型', '溫柔觀察型', '微醺直覺型'];
  if (id.trim().isEmpty) return fallbacks[index % fallbacks.length];
  if (id.length > 12 || RegExp(r'^[a-zA-Z0-9_\-]{10,}$').hasMatch(id)) {
    return fallbacks[index % fallbacks.length];
  }
  return id;
}

class ProfilePhoto extends StatelessWidget {
  final String? imageUrl;
  final File? imageFile;
  final double size;
  final VoidCallback? onTap;

  const ProfilePhoto({
    super.key,
    this.imageUrl,
    this.imageFile,
    this.size = 120,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (imageFile != null) {
      child = Image.file(imageFile!, fit: BoxFit.cover);
    } else if (imageUrl != null && imageUrl!.isNotEmpty) {
      child = Image.network(imageUrl!, fit: BoxFit.cover);
    } else {
      child = Icon(
        Icons.person,
        size: size * 0.42,
        color: DreamyColors.brand(context),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: GlowAvatar(
        size: size,
        child: DreamyColors.isPixelSnes(context)
            ? ClipRRect(
                borderRadius: BorderRadius.circular(0),
                child: SizedBox.expand(child: child),
              )
            : ClipOval(child: SizedBox.expand(child: child)),
      ),
    );
  }
}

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
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill ?? tokens.glassFill,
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
        ),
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
              fontSize: 18,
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
              fontSize: 12,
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
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: tokens.onSurfaceVariant,
                      fontSize: 14,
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
          fontSize: 12.5,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
