import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../services/matchmaking_api_service.dart';
import '../theme/app_theme.dart';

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

  static bool isLight(BuildContext context) =>
      !isRetro(context) && Theme.of(context).brightness == Brightness.light;

  static bool isNightBlue(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kNightBluePrimary;

  static Color background(BuildContext context) => isRetro(context)
      ? kRetroBackground
      : isLight(context)
      ? kLightBackground
      : isNightBlue(context)
      ? kNightBlueBackground
      : kBackground;

  static Color surface(BuildContext context) => isRetro(context)
      ? kRetroSurface
      : isLight(context)
      ? kLightSurface
      : isNightBlue(context)
      ? kNightBlueSurface
      : kSurface;

  static Color surface2(BuildContext context) => isRetro(context)
      ? kRetroSurface2
      : isLight(context)
      ? kLightSurface2
      : isNightBlue(context)
      ? kNightBlueSurface2
      : kSurface2;

  static Color brand(BuildContext context) => isRetro(context)
      ? kRetroPeach
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color textPrimaryColor(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color textSubColor(BuildContext context) => isRetro(context)
      ? kRetroTextSecondary
      : isLight(context)
      ? kLightTextSub
      : isNightBlue(context)
      ? kNightBlueTextSecondary
      : kTextPrimary.withValues(alpha: 0.72);

  static Color bubbleAI(BuildContext context) => isRetro(context)
      ? kRetroBubbleAI
      : isLight(context)
      ? kLightBubbleAI
      : isNightBlue(context)
      ? kNightBlueBubbleAI
      : kBubbleAI;

  static Color bubbleUser(BuildContext context) => isRetro(context)
      ? kRetroBubbleUser
      : isLight(context)
      ? kLightBubbleUser
      : isNightBlue(context)
      ? kNightBlueBubbleUser
      : kBubbleUser;

  static Color userBubbleText(BuildContext context) => isRetro(context)
      ? Colors.white
      : isLight(context) || isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color aiBubbleText(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color avatarFill(BuildContext context) => isRetro(context)
      ? kRetroPeach
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color avatarIcon(BuildContext context) => isRetro(context)
      ? Colors.white
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color border(BuildContext context) => isRetro(context)
      ? kRetroBorder
      : isNightBlue(context)
      ? kNightBlueBorder
      : textPrimaryColor(
          context,
        ).withValues(alpha: isLight(context) ? 0.12 : 0.07);

  static Color brandForeground(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isNightBlue(context)
      ? Colors.white
      : isLight(context)
      ? kLightTextPrimary
      : kTextDark;

  static List<BoxShadow> cardShadow(BuildContext context) {
    if (!isLight(context)) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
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
    if (!isLight(context)) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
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

  const DreamyBackground({
    super.key,
    required this.child,
    this.includeWave = true,
    this.topBlur = true,
    this.padding,
  });

  @override
  State<DreamyBackground> createState() => _DreamyBackgroundState();
}

class _DreamyBackgroundState extends State<DreamyBackground> {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: DreamyColors.background(context),
      child: CustomPaint(
        painter: DreamyColors.isRetro(context) ? _RetroDotPainter() : null,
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
    final effectiveRadius = DreamyColors.isRetro(context)
        ? math.min(radius, 10.0)
        : radius;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? DreamyColors.surface(context),
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: border ?? Border.all(color: DreamyColors.border(context)),
        boxShadow: boxShadow ?? DreamyColors.cardShadow(context),
      ),
      child: child,
    );

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(effectiveRadius),
      child: blur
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
    final effectiveRadius = DreamyColors.isRetro(context)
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
            color: outlined
                ? DreamyColors.textPrimaryColor(context).withValues(
                    alpha: DreamyColors.isLight(context) ? 0.30 : 0.40,
                  )
                : DreamyColors.brand(context),
            width: 1,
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
    final themeProvider = Provider.of<ThemeProvider>(context);
    final enableLiquidGlass = themeProvider.enableLiquidGlass;

    if (!enableLiquidGlass) {
      return SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: DreamyColors.isLight(context)
                ? Colors.white.withValues(alpha: 0.95)
                : DreamyColors.surface2(context).withValues(
                    alpha: DreamyColors.isNightBlue(context) ? 0.96 : 0.88,
                  ),
            borderRadius: BorderRadius.circular(isRetro ? 10 : 28),
            border: Border.all(
              color: isRetro || DreamyColors.isNightBlue(context)
                  ? DreamyColors.border(context)
                  : DreamyColors.textPrimaryColor(context).withValues(
                      alpha: DreamyColors.isLight(context) ? 0.08 : 0.10,
                    ),
            ),
            boxShadow: DreamyColors.isLight(context)
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ]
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
                    curve: Curves.easeOutBack,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(isRetro ? 7 : 20),
                      color: active
                          ? DreamyColors.brand(context).withValues(
                              alpha: isRetro
                                  ? 0.18
                                  : DreamyColors.isLight(context)
                                  ? 0.9
                                  : DreamyColors.isNightBlue(context)
                                  ? 0.16
                                  : 0.16,
                            )
                          : Colors.transparent,
                      boxShadow: active && DreamyColors.isLight(context)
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
                            ? (DreamyColors.isLight(context)
                                  ? DreamyColors.kLightTextPrimary
                                  : DreamyColors.brand(context))
                            : DreamyColors.textSubColor(context).withValues(
                                alpha: DreamyColors.isLight(context)
                                    ? 0.55
                                    : 0.7,
                              ),
                        size: 25,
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

    final borderRadiusVal = isRetro ? 10.0 : 28.0;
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
      minimum: const EdgeInsets.fromLTRB(24, 0, 24, 16),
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
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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
                        borderRadius: BorderRadius.circular(isRetro ? 7 : 20),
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
                            height: 48,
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
                                  size: 25,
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

  const GlowAvatar({
    super.key,
    this.size = 56,
    this.image,
    this.fallbackIcon = Icons.person,
    this.child,
    this.glowColor = DreamyColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    final isRetro = DreamyColors.isRetro(context);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: isRetro ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: isRetro ? BorderRadius.circular(7) : null,
        border: isRetro
            ? Border.all(color: DreamyColors.border(context))
            : null,
        color: DreamyColors.avatarFill(context),
        boxShadow: DreamyColors.brandShadowFor(context),
      ),
      child: ClipRRect(
        borderRadius: isRetro
            ? BorderRadius.circular(5)
            : BorderRadius.circular(size),
        child: Container(
          color: DreamyColors.avatarFill(context),
          child:
              child ??
              (image != null
                  ? Image(image: image!, fit: BoxFit.cover)
                  : Icon(
                      fallbackIcon,
                      color: DreamyColors.avatarIcon(context),
                      size: size * 0.46,
                    )),
        ),
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: filled ? DreamyColors.brand(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(
          DreamyColors.isRetro(context) ? 6 : 999,
        ),
        border: Border.all(
          color: filled
              ? DreamyColors.brand(context)
              : DreamyColors.border(context),
          width: 1,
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

  FlowerBloomPainter({
    required this.bloom,
    required this.idle,
    required this.isLight,
    required this.isNightBlue,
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
          (isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isLight ? 0.25 : 0.6)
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
      ..color = (isLight ? DreamyColors.kLightTextPrimary : Colors.white)
          .withValues(alpha: (isLight ? 0.7 : 0.88) * centerProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(Offset.zero, 9, ringPaint);
    final dotPaint = Paint()
      ..color =
          (isLight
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
          (isLight
                  ? DreamyColors.kLightTextPrimary
                  : isNightBlue
                  ? DreamyColors.kNightBlueTextPrimary
                  : DreamyColors.kBrand)
              .withValues(alpha: isLight ? 0.15 : 0.38)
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
          (isLight
                  ? DreamyColors.kLightBrand
                  : isNightBlue
                  ? DreamyColors.kNightBluePrimary
                  : DreamyColors.kBrand)
              .withValues(
                alpha: isLight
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
    if (isLight) {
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
        oldDelegate.isNightBlue != isNightBlue;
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
                shape: BoxShape.circle,
                color: DreamyColors.isLight(context)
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
        child: ClipOval(child: SizedBox.expand(child: child)),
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
