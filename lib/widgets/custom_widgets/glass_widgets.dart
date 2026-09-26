import 'package:dating_app/theme/app_typography.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' hide GlassCard;
import 'package:provider/provider.dart';

import '../../services/app_voice/app_voice_interaction.dart';
import '../../theme/app_theme.dart';
import '../../theme/ethereal_drift_tokens.dart';
import 'dreamy_colors.dart';

/// Keeps the main tabs' common illustration outside their sliding content.
class SharedDreamyBackground extends StatelessWidget {
  const SharedDreamyBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DreamyBackground(child: _SharedDreamyBackgroundScope(child: child));
  }
}

class _SharedDreamyBackgroundScope extends InheritedWidget {
  const _SharedDreamyBackgroundScope({required super.child});

  @override
  bool updateShouldNotify(_SharedDreamyBackgroundScope oldWidget) => false;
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
    if (DreamyColors.isEtherealDrift(context) &&
        widget.imageAsset == null &&
        widget.imageOpacity == null &&
        context
                .dependOnInheritedWidgetOfExactType<
                  _SharedDreamyBackgroundScope
                >() !=
            null) {
      return Padding(
        padding: widget.padding ?? EdgeInsets.zero,
        child: widget.child,
      );
    }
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
    final painter = DreamyColors.isRetro(context) ? _RetroDotPainter() : null;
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
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? DreamyColors.surface(context),
        borderRadius: BorderRadius.circular(radius),
        border:
            border ?? Border.all(color: DreamyColors.border(context), width: 1),
        boxShadow: boxShadow ?? DreamyColors.cardShadow(context),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: (blur && !kIsWeb)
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

  void _resetPressed() {
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapCancel: widget.onTap == null ? null : _resetPressed,
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              _resetPressed();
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
          borderRadius: BorderRadius.circular(radius),
          color: outlined
              ? DreamyColors.surface(context).withValues(alpha: 0.5)
              : DreamyColors.brand(context),
          border: Border.all(
            color: outlined
                ? DreamyColors.border(context)
                : DreamyColors.brand(context),
            width: 1.2,
          ),
          boxShadow: outlined ? null : DreamyColors.brandShadowFor(context),
        ),
        child: DefaultTextStyle(
          style: TextStyle(
            color: outlined
                ? DreamyColors.textPrimaryColor(context)
                : DreamyColors.brandForeground(context),
            fontSize: AppFontSize.medium,
            fontWeight: outlined ? FontWeight.w500 : FontWeight.w600,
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
  final String? counterText;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  final Color? borderColor;
  final double? borderWidth;
  final Color? fillColor;
  final List<BoxShadow>? boxShadow;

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
    this.counterText,
    this.enabled = true,
    this.onSubmitted,
    this.borderColor,
    this.borderWidth,
    this.fillColor,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBorderColor =
        borderColor ?? DreamyColors.border(context).withValues(alpha: 0.75);
    final effectiveBorderWidth = borderWidth ?? 1.5;

    final field = TextFormField(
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
        fontSize: AppFontSize.medium,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        labelText: label,
        counterText: counterText,
        labelStyle: TextStyle(
          fontSize: AppFontSize.medium,
          color: DreamyColors.textSubColor(context),
        ),
        floatingLabelStyle: TextStyle(
          fontSize: AppFontSize.small,
          color: DreamyColors.brand(context),
        ),
        hintText: hint,
        hintStyle: TextStyle(
          fontSize: AppFontSize.medium,
          color: DreamyColors.textSubColor(context).withValues(alpha: 0.6),
        ),
        counterStyle: TextStyle(
          color: DreamyColors.textSubColor(context),
          fontSize: AppFontSize.small,
        ),
        filled: true,
        fillColor: fillColor ?? DreamyColors.surface(context),
        prefixIcon: Icon(prefixIcon, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
        suffixIcon: suffixIcon == null
            ? null
            : IconButton(
                onPressed: onSuffixTap,
                icon: Icon(suffixIcon, size: 18),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                style: IconButton.styleFrom(
                  minimumSize: const Size(36, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                ),
              ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: effectiveBorderColor,
            width: effectiveBorderWidth,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: borderColor ?? DreamyColors.brand(context),
            width: effectiveBorderWidth,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.error,
            width: 1.5,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.error,
            width: 1.5,
          ),
        ),
      ),
    );

    if (boxShadow != null && boxShadow!.isNotEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          boxShadow: boxShadow,
        ),
        child: field,
      );
    }
    return field;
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
  final String? counterText;
  final Color? borderColor;
  final double? borderWidth;
  final Color? fillColor;
  final List<BoxShadow>? boxShadow;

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
    this.counterText,
    this.borderColor,
    this.borderWidth,
    this.fillColor,
    this.boxShadow,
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
      counterText: counterText,
      borderColor: borderColor,
      borderWidth: borderWidth,
      fillColor: fillColor,
      boxShadow: boxShadow,
    );
  }
}

/// Text input styled like the system-interception message panel: small
/// rounded corners, thin border, filled surface background.
class SystemInputField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final String? label;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final TextInputType? keyboardType;
  final FocusNode? focusNode;
  final VoidCallback? onTap;
  final double? fontSize;
  final String? counterText;
  final EdgeInsetsGeometry? contentPadding;
  final double? borderWidth;
  final Color? borderColor;
  final BorderRadius? borderRadius;
  final StrutStyle? strutStyle;

  const SystemInputField({
    super.key,
    required this.controller,
    this.hint,
    this.label,
    this.minLines = 1,
    this.maxLines = 1,
    this.maxLength,
    this.enabled = true,
    this.onSubmitted,
    this.textInputAction,
    this.keyboardType,
    this.focusNode,
    this.onTap,
    this.fontSize,
    this.counterText,
    this.contentPadding,
    this.borderWidth,
    this.borderColor,
    this.borderRadius,
    this.strutStyle,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius = borderRadius ?? BorderRadius.circular(10);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onTap: onTap,
      enabled: enabled,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      textInputAction: textInputAction,
      keyboardType: keyboardType,
      onSubmitted: onSubmitted,
      cursorColor: DreamyColors.textPrimaryColor(context),
      strutStyle: strutStyle,
      style: TextStyle(
        color: DreamyColors.textPrimaryColor(context),
        fontSize: AppFontSize.resolve(fontSize),
        height: strutStyle != null ? (strutStyle!.height ?? 1.0) : null,
      ),
      decoration: InputDecoration(
        hintText: hint,
        labelText: label,
        hintStyle: TextStyle(
          color: DreamyColors.textSubColor(context).withValues(alpha: 0.7),
          fontSize: AppFontSize.small,
        ),
        labelStyle: TextStyle(
          color: DreamyColors.textSubColor(context),
          fontSize: AppFontSize.small,
        ),
        filled: true,
        fillColor: DreamyColors.surface(context),
        isDense: true,
        contentPadding:
            contentPadding ??
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        counterStyle: TextStyle(
          color: DreamyColors.textSubColor(context),
          fontSize: AppFontSize.small,
        ),
        counterText: counterText,
        border: OutlineInputBorder(
          borderRadius: effectiveBorderRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: effectiveBorderRadius,
          borderSide: BorderSide(
            color:
                borderColor ??
                DreamyColors.border(context).withValues(alpha: 0.75),
            width: borderWidth ?? 1.5,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: effectiveBorderRadius,
          borderSide: BorderSide(
            color: borderColor ?? DreamyColors.brand(context),
            width: borderWidth ?? 1.5,
          ),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: effectiveBorderRadius,
          borderSide: BorderSide(
            color:
                borderColor ??
                DreamyColors.border(context).withValues(alpha: 0.4),
            width: borderWidth ?? 1.5,
          ),
        ),
      ),
    );
  }
}

class FloatingNavBar extends StatefulWidget {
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
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<FloatingNavBar> {
  int? _focusedIndex;

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final themeProvider = Provider.of<ThemeProvider>(context);
    final enableGlass = themeProvider.enableLiquidGlass;

    // Otter warm palette for nav bar background
    final navBgColor = tokens.isDark
        ? const Color(0xFF181E2C).withValues(
            alpha: 0.94,
          ) // Midnight navy warm container
        : const Color(
            0xFFFFEFE2,
          ).withValues(alpha: 0.95); // Warm cream peach container

    final gradientBg = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: tokens.isDark
          ? [const Color(0xFF1E2536), const Color(0xFF141926)]
          : [const Color(0xFFFFF3E8), const Color(0xFFFFE8D6)],
    );

    final borderColor = tokens.isDark
        ? const Color(0xFF384052)
        : const Color(0xFFE8D0BE);

    final shadows = [
      BoxShadow(
        color: tokens.isDark
            ? Colors.black.withValues(alpha: 0.35)
            : const Color(0xFF7D5233).withValues(alpha: 0.12),
        blurRadius: 20,
        offset: const Offset(0, 6),
      ),
    ];
    final scaledLabelHeight = MediaQuery.textScalerOf(
      context,
    ).scale(AppFontSize.small);
    // Keep the compact 60px bar at the default scale, but give large text
    // enough vertical room instead of clipping the icon/label stack.
    final navHeight = scaledLabelHeight <= AppFontSize.small
        ? 60.0
        : 48.0 + scaledLabelHeight;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        height: navHeight,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: navBgColor,
          gradient: gradientBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: shadows,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            final tabWidth =
                totalWidth / (widget.items.isEmpty ? 1 : widget.items.length);

            return Stack(
              children: [
                // 1. Non-glass mode indicator (underneath the items)
                if (!enableGlass)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    left: widget.selectedIndex * tabWidth,
                    width: tabWidth,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: tokens.primary.withValues(
                          alpha: tokens.isDark ? 0.28 : 0.16,
                        ),
                        border: Border.all(
                          color: tokens.primary.withValues(
                            alpha: tokens.isDark ? 0.50 : 0.38,
                          ),
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),

                // 2. Items (Icons and Text)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(widget.items.length, (index) {
                    final item = widget.items[index];
                    final active = widget.selectedIndex == index;
                    final activeColor = active
                        ? DreamyColors.brand(context)
                        : DreamyColors.textSubColor(
                            context,
                          ).withValues(alpha: tokens.isDark ? 0.7 : 0.6);

                    return Expanded(
                      child: AppVoiceInteractionAnchor(
                        anchorIds: <String>[
                          if (item.voiceAnchorId != null) item.voiceAnchorId!,
                        ],
                        child: Semantics(
                          container: true,
                          button: true,
                          selected: active,
                          label: item.label,
                          hint: active ? '目前頁面' : '前往${item.label}',
                          onTap: () => widget.onSelected(index),
                          child: Tooltip(
                            message: item.label,
                            preferBelow: false,
                            child: FocusableActionDetector(
                              mouseCursor: SystemMouseCursors.click,
                              onShowFocusHighlight: (focused) {
                                if (!focused || !mounted) return;
                                setState(() => _focusedIndex = index);
                              },
                              onFocusChange: (focused) {
                                if (!mounted) return;
                                setState(() {
                                  _focusedIndex = focused
                                      ? index
                                      : (_focusedIndex == index
                                            ? null
                                            : _focusedIndex);
                                });
                              },
                              shortcuts: const <ShortcutActivator, Intent>{
                                SingleActivator(LogicalKeyboardKey.enter):
                                    ActivateIntent(),
                                SingleActivator(LogicalKeyboardKey.space):
                                    ActivateIntent(),
                              },
                              actions: <Type, Action<Intent>>{
                                ActivateIntent: CallbackAction<ActivateIntent>(
                                  onInvoke: (_) {
                                    widget.onSelected(index);
                                    return null;
                                  },
                                ),
                              },
                              child: PressableScale(
                                onTap: () => widget.onSelected(index),
                                pressedScale: 0.94,
                                child: Container(
                                  key: ValueKey('floating-nav-focus-$index'),
                                  decoration: BoxDecoration(
                                    color: _focusedIndex == index
                                        ? tokens.primary.withValues(alpha: .08)
                                        : Colors.transparent,
                                    border: _focusedIndex == index
                                        ? Border.all(
                                            color: tokens.primary,
                                            width: 2,
                                          )
                                        : null,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  alignment: Alignment.center,
                                  child: AnimatedScale(
                                    scale: active
                                        ? (enableGlass ? 1.15 : 1.06)
                                        : 1.0,
                                    duration: const Duration(milliseconds: 260),
                                    curve: Curves.easeOutCubic,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        item.assetPath != null
                                            ? AnimatedOpacity(
                                                duration: const Duration(
                                                  milliseconds: 200,
                                                ),
                                                opacity: active ? 1.0 : 0.6,
                                                child: Image.asset(
                                                  item.assetPath!,
                                                  height: 28,
                                                  cacheWidth: 60,
                                                  fit: BoxFit.contain,
                                                  errorBuilder:
                                                      (
                                                        context,
                                                        error,
                                                        stackTrace,
                                                      ) {
                                                        return Icon(
                                                          item.icon ??
                                                              Icons.circle,
                                                          size: 28,
                                                          color: activeColor,
                                                        );
                                                      },
                                                ),
                                              )
                                            : Icon(
                                                active
                                                    ? (item.activeIcon ??
                                                          item.icon)
                                                    : item.icon,
                                                color: activeColor,
                                                size: 28,
                                              ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.label,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: AppFontSize.small,
                                            fontWeight: active
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            color: activeColor,
                                            height: 1.0,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),

                // 3. Liquid Glass Indicator (Placed ABOVE the items for real liquid glass refraction)
                // Completely transparent without tint colors or heavy borders
                // Expanded size: slightly wider and taller than default tab bounds
                if (enableGlass && !kIsWeb)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutBack,
                    left: widget.selectedIndex * tabWidth - 4, // 向外延伸寬度
                    width: tabWidth + 8, // 增大寬度
                    top: -4, // 向上延伸
                    bottom: -4, // 向下延伸
                    child: IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 1,
                        ),
                        child: AdaptiveGlass(
                          quality: GlassQuality.premium,
                          shape: LiquidRoundedSuperellipse(borderRadius: 22.0),
                          settings: LiquidGlassSettings(
                            blur: 0.1,
                            glassColor: Colors.transparent,
                            refractiveIndex: 1.03,
                            thickness: 20,
                            chromaticAberration: 0.02,
                            lightIntensity: 0.45,
                            specularSharpness: GlassSpecularSharpness.sharp,
                            visibility: 1,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class FloatingNavItem {
  final IconData? icon;
  final IconData? activeIcon;
  final String? assetPath;
  final String label;
  final String? voiceAnchorId;

  const FloatingNavItem({
    this.icon,
    this.activeIcon,
    this.assetPath,
    required this.label,
    this.voiceAnchorId,
  });
}
