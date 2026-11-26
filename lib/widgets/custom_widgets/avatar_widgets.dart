import 'package:dating_app/theme/app_typography.dart';
import '../cached_app_image.dart';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/ethereal_drift_tokens.dart';
import 'dreamy_colors.dart';
import 'glass_widgets.dart';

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

  static const String kDefaultUserAvatarAsset =
      'assets/images/navbar_profile.webp';

  // AI / mediator / spirit-guide fallback icons that should be replaced by the
  // otter mascot in the Otter theme.
  static const _mascotIcons = <IconData>[
    Icons.auto_awesome,
    Icons.psychology_alt,
    Icons.dark_mode_rounded,
    Icons.favorite,
  ];

  @override
  Widget build(BuildContext context) {
    final isRetro = DreamyColors.isRetro(context);
    final isDrift = DreamyColors.isEtherealDrift(context);
    final isDefaultUser =
        image == null && child == null && fallbackIcon == Icons.person;
    final useMascot =
        useOtterMascot &&
        isDrift &&
        image == null &&
        child == null &&
        !isDefaultUser &&
        _mascotIcons.contains(fallbackIcon);

    final shouldClip = clipCircle ?? !useMascot;

    final content =
        child ??
        (image != null
            ? Image(
                image: image!,
                fit: BoxFit.cover,
                width: size,
                height: size,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.asset(
                  kDefaultUserAvatarAsset,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                ),
              )
            : isDefaultUser
            ? Image.asset(
                kDefaultUserAvatarAsset,
                fit: BoxFit.cover,
                width: size,
                height: size,
              )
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

    if (!shouldClip) {
      return SizedBox(width: size, height: size, child: content);
    }

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: isRetro || !shouldClip ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: isRetro
            ? BorderRadius.circular(7)
            : !shouldClip
            ? BorderRadius.circular(12)
            : null,
        border: isRetro
            ? Border.all(color: DreamyColors.border(context))
            : null,
        color: useMascot
            ? Colors.transparent
            : DreamyColors.avatarFill(context),
        boxShadow: useMascot ? const [] : DreamyColors.brandShadowFor(context),
      ),
      child: shouldClip
          ? ClipRRect(
              borderRadius: isRetro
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
        borderRadius: BorderRadius.circular(999),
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
              fontSize: AppFontSize.small,
              fontWeight: filled ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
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
      child = CachedAppImage(id: imageUrl!, url: true, fit: BoxFit.cover);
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

class _AvatarContextMenuOverlay extends StatefulWidget {
  final double left;
  final double top;
  final double menuWidth;
  final double menuHeight;
  final String userName;
  final VoidCallback onViewProfile;
  final VoidCallback onDismiss;

  const _AvatarContextMenuOverlay({
    required this.left,
    required this.top,
    required this.menuWidth,
    required this.menuHeight,
    required this.userName,
    required this.onViewProfile,
    required this.onDismiss,
  });

  @override
  State<_AvatarContextMenuOverlay> createState() =>
      _AvatarContextMenuOverlayState();
}

class _AvatarContextMenuOverlayState extends State<_AvatarContextMenuOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _scaleAnim = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    );
    _fadeAnim = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _dismiss() async {
    await _controller.reverse();
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = DreamyColors.textPrimaryColor(context);
    final brandColor = DreamyColors.brand(context);

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _dismiss,
            onSecondaryTap: _dismiss,
            child: Container(color: Colors.transparent),
          ),
        ),
        Positioned(
          left: widget.left,
          top: widget.top,
          width: widget.menuWidth,
          height: widget.menuHeight,
          child: ScaleTransition(
            scale: _scaleAnim,
            alignment: Alignment.topCenter,
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Material(
                color: Colors.transparent,
                child: SizedBox(
                  width: widget.menuWidth,
                  height: widget.menuHeight,
                  child: GlassCard(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    onTap: () {
                      _dismiss();
                      widget.onViewProfile();
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.person_outline_rounded,
                          size: 18,
                          color: brandColor,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '查看個人頁面',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: AppFontSize.medium,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows a glass contextual popover anchored right next to an avatar target on screen.
void showAvatarContextMenu({
  required BuildContext context,
  required Offset targetOffset,
  required Size targetSize,
  required String userName,
  required VoidCallback onViewProfile,
}) {
  final overlayState = Overlay.of(context);
  final screenSize = MediaQuery.of(context).size;

  const double menuWidth = 168.0;
  const double menuHeight = 52.0;

  final double targetCenterX = targetOffset.dx + (targetSize.width / 2.0);
  double left = (targetCenterX - (menuWidth / 2.0)).clamp(
    16.0,
    math.max(16.0, screenSize.width - menuWidth - 16.0),
  );

  final double topPadding = MediaQuery.of(context).padding.top + 12.0;
  final double bottomPadding = MediaQuery.of(context).padding.bottom + 12.0;

  double top = targetOffset.dy + targetSize.height + 6.0;
  if (top + menuHeight > screenSize.height - bottomPadding) {
    top = targetOffset.dy - menuHeight - 6.0;
  }
  top = top.clamp(
    topPadding,
    math.max(topPadding, screenSize.height - menuHeight - bottomPadding),
  );

  late OverlayEntry overlayEntry;
  overlayEntry = OverlayEntry(
    builder: (ctx) {
      return _AvatarContextMenuOverlay(
        left: left,
        top: top,
        menuWidth: menuWidth,
        menuHeight: menuHeight,
        userName: userName,
        onViewProfile: () {
          overlayEntry.remove();
          onViewProfile();
        },
        onDismiss: () {
          overlayEntry.remove();
        },
      );
    },
  );

  overlayState.insert(overlayEntry);
}
