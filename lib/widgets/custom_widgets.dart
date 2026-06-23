import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/matchmaking_api_service.dart';
import '../theme/app_theme.dart';

class DreamyColors {
  static const midnight = AppTheme.midnight;
  static const midnight2 = AppTheme.midnight2;
  static const indigo = AppTheme.indigo;
  static const deepPurple = AppTheme.deepPurple;
  static const primary = AppTheme.primary;
  static const primaryDark = AppTheme.primaryDark;
  static const accent = AppTheme.accent;
  static const hotPink = AppTheme.hotPink;
  static const cyan = AppTheme.cyan;
  static const textPrimary = AppTheme.textPrimary;
  static const textSecondary = AppTheme.textSecondary;
  static const textMuted = AppTheme.textMuted;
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

class _DreamyBackgroundState extends State<DreamyBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: DreamyColors.midnight,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    DreamyColors.midnight,
                    DreamyColors.midnight2,
                    DreamyColors.indigo,
                    DreamyColors.deepPurple,
                  ],
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = _controller.value * math.pi * 2;
              return Stack(
                children: [
                  _GlowBlob(
                    size: 300,
                    color: DreamyColors.primary,
                    top: -90 + math.sin(t) * 16,
                    left: -100 + math.cos(t) * 12,
                    opacity: 0.30,
                  ),
                  _GlowBlob(
                    size: 360,
                    color: DreamyColors.cyan,
                    right: -150 + math.sin(t * 0.8) * 18,
                    bottom: 30 + math.cos(t * 0.8) * 18,
                    opacity: 0.18,
                  ),
                  _GlowBlob(
                    size: 260,
                    color: DreamyColors.accent,
                    top:
                        MediaQuery.of(context).size.height * 0.34 +
                        math.cos(t * 0.6) * 18,
                    right: -70 + math.sin(t * 0.6) * 10,
                    opacity: 0.16,
                  ),
                ],
              );
            },
          ),
          if (widget.includeWave)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: CustomPaint(
                size: const Size(double.infinity, 150),
                painter: DreamyWavePainter(),
              ),
            ),
          if (widget.topBlur) const _TopBlurVeil(),
          Positioned.fill(
            child: Padding(
              padding: widget.padding ?? EdgeInsets.zero,
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class _TopBlurVeil extends StatelessWidget {
  const _TopBlurVeil();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: MediaQuery.of(context).padding.top + 104,
      child: IgnorePointer(
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    DreamyColors.midnight.withValues(alpha: 0.28),
                    DreamyColors.midnight.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowBlob extends StatelessWidget {
  final double size;
  final Color color;
  final double opacity;
  final double? top;
  final double? left;
  final double? right;
  final double? bottom;

  const _GlowBlob({
    required this.size,
    required this.color,
    required this.opacity,
    this.top,
    this.left,
    this.right,
    this.bottom,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: IgnorePointer(
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 46, sigmaY: 46),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: opacity),
                  color.withValues(alpha: opacity * 0.34),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DreamyWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x22FFFFFF), Color(0x05000000)],
      ).createShader(Offset.zero & size)
      ..style = PaintingStyle.fill;

    final path = Path()..moveTo(0, size.height * 0.58);
    for (var x = 0.0; x <= size.width; x += 12) {
      final y =
          size.height * 0.58 +
          math.sin(x / size.width * math.pi * 2.2) * 18 +
          math.sin(x / size.width * math.pi * 4.3) * 7;
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, paint);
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

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 24,
    this.opacity = 0.052,
    this.onTap,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: opacity),
            borderRadius: BorderRadius.circular(radius),
            border:
                border ??
                Border.all(color: Colors.white.withValues(alpha: 0.10)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 46,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: child,
        ),
      ),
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
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, color: DreamyColors.textPrimary, size: 19),
          const SizedBox(width: 8),
        ],
        Flexible(child: child),
      ],
    );

    return PressableScale(
      onTap: onPressed,
      pressedScale: 0.96,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: height,
            padding: padding,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: outlined
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        DreamyColors.primary.withValues(alpha: 0.30),
                        DreamyColors.hotPink.withValues(alpha: 0.22),
                      ],
                    ),
              color: outlined ? Colors.white.withValues(alpha: 0.045) : null,
              border: Border.all(
                color: outlined
                    ? Colors.white.withValues(alpha: 0.13)
                    : Colors.white.withValues(alpha: 0.08),
              ),
              boxShadow: outlined
                  ? null
                  : [
                      BoxShadow(
                        color: DreamyColors.primary.withValues(alpha: 0.14),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
            ),
            child: DefaultTextStyle(
              style: const TextStyle(
                color: DreamyColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
              child: content,
            ),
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
      cursorColor: DreamyColors.accent,
      style: const TextStyle(
        color: DreamyColors.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterStyle: const TextStyle(color: DreamyColors.textMuted),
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

class GradientButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final List<Color>? gradientColors;
  final double height;
  final double borderRadius;

  const GradientButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.gradientColors,
    this.height = 56,
    this.borderRadius = 20,
  });

  @override
  Widget build(BuildContext context) {
    return GlowButton(
      onPressed: onPressed,
      height: height,
      radius: borderRadius,
      child: child,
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
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.055),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.24),
                  blurRadius: 34,
                  offset: const Offset(0, 16),
                ),
              ],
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
                        borderRadius: BorderRadius.circular(22),
                        gradient: active
                            ? LinearGradient(
                                colors: [
                                  Colors.white.withValues(alpha: 0.12),
                                  DreamyColors.primary.withValues(alpha: 0.12),
                                  DreamyColors.hotPink.withValues(alpha: 0.09),
                                ],
                              )
                            : null,
                        border: active
                            ? Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              )
                            : null,
                        boxShadow: active
                            ? [
                                BoxShadow(
                                  color: DreamyColors.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ]
                            : null,
                      ),
                      child: Tooltip(
                        message: item.label,
                        child: Icon(
                          active ? item.activeIcon : item.icon,
                          color: active ? Colors.white : DreamyColors.textMuted,
                          size: 25,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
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
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [glowColor, DreamyColors.accent]),
        boxShadow: [
          BoxShadow(
            color: glowColor.withValues(alpha: 0.38),
            blurRadius: 20,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipOval(
        child: Container(
          color: DreamyColors.indigo,
          child:
              child ??
              (image != null
                  ? Image(image: image!, fit: BoxFit.cover)
                  : Icon(
                      fallbackIcon,
                      color: DreamyColors.textPrimary,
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

  const VibeTag(this.label, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: DreamyColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: DreamyColors.accent, size: 14),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              color: DreamyColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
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
                color: DreamyColors.accent.withValues(alpha: 0.9),
              ),
            ),
          ),
        if (widget.label != null) ...[
          const SizedBox(width: 8),
          Text(
            widget.label!,
            style: const TextStyle(color: DreamyColors.textSecondary),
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
                  child: const Icon(
                    Icons.auto_awesome,
                    color: DreamyColors.accent,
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
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  const MatchRevealCard({
    super.key,
    required this.candidate,
    required this.index,
    this.decision,
    required this.isPending,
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
    final name = dreamyFallbackName(candidate.userId, index);
    final score = 87 + (index * 3 % 9);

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
        radius: 28,
        opacity: 0.06,
        border: Border.all(color: DreamyColors.primary.withValues(alpha: 0.16)),
        child: Stack(
          children: [
            const _GlowBlob(
              size: 150,
              color: DreamyColors.accent,
              opacity: 0.24,
              right: -40,
              top: -40,
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    VibeTag('$score% 契合度', icon: Icons.favorite),
                    const Spacer(),
                    const Icon(Icons.auto_awesome, color: DreamyColors.accent),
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
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  candidate.recommendationReason.isEmpty
                      ? 'AI 覺得你們可能會聊到忘記時間，從生活節奏到情緒回應都有很自然的接點。'
                      : candidate.recommendationReason,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                if (decision != null)
                  SparkleEffect(
                    active:
                        decision!.contains('送出') || decision!.contains('接受'),
                    child: VibeTag(decision!, icon: Icons.check_circle),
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
                          child: const Text('發送邀請'),
                        ),
                      ),
                    ],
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
        color: DreamyColors.textPrimary,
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
