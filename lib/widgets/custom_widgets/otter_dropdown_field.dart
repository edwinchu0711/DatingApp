import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

import '../../theme/ethereal_drift_tokens.dart';
import 'glass_widgets.dart';

/// A dropdown field styled for the Otter (Ethereal Drift) design system.
///
/// Replaces every `DropdownButton` / `DropdownButtonFormField` call site with
/// a unified look: a pill-shaped input-like field that, when tapped, floats a
/// pure-color rounded card below it listing the options with a check icon on
/// the selected item.
///
/// Two modes:
/// - **Form mode** (default): full-width field with label + prefix icon, drop-in
///   replacement for `DropdownButtonFormField` inside forms.
/// - **Inline mode** (`inline: true`): no border/fill — just the current value
///   text + chevron, for use as a settings-tile trailing widget.
class OtterDropdownField<T> extends StatefulWidget {
  final List<DropdownMenuItem<T>> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final String? labelText;
  final IconData? prefixIcon;
  final bool isExpanded;
  final bool inline;
  final String? hintText;
  final String? Function(T?)? validator;
  final Color? borderColor;
  final double? borderWidth;
  final Color? fillColor;
  final List<BoxShadow>? boxShadow;

  const OtterDropdownField({
    super.key,
    required this.items,
    this.value,
    this.onChanged,
    this.labelText,
    this.prefixIcon,
    this.isExpanded = false,
    this.inline = false,
    this.hintText,
    this.validator,
    this.borderColor,
    this.borderWidth,
    this.fillColor,
    this.boxShadow,
  });

  @override
  State<OtterDropdownField<T>> createState() => _OtterDropdownFieldState<T>();
}

class _OtterDropdownFieldState<T> extends State<OtterDropdownField<T>> {
  final GlobalKey _fieldKey = GlobalKey();
  OverlayEntry? _overlayEntry;
  bool _isOpen = false;

  String? _labelFor(T? value) {
    if (value == null) return null;
    for (final item in widget.items) {
      if (item.value == value) {
        final child = item.child;
        if (child is Text) return child.data;
        if (child is Center && child.child is Text) {
          return (child.child as Text).data;
        }
      }
    }
    return null;
  }

  void _toggleOverlay() {
    if (_isOpen) {
      _closeOverlay();
    } else {
      _openOverlay();
    }
  }

  void _openOverlay() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final renderBox =
        _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final fieldOrigin = renderBox.localToGlobal(Offset.zero);
    final fieldSize = renderBox.size;
    final fieldBottom = fieldOrigin.dy + fieldSize.height;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = OtterTokens.of(context);
    final screenPadding = MediaQuery.of(context).padding;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        final mq = MediaQuery.of(overlayContext);
        final screenWidth = mq.size.width;
        final screenHeight = mq.size.height;

        // Desired menu width: field width, but clamped so the menu never
        // spills past the screen horizontal margins.
        final horizontalMargin = 16.0;
        var menuWidth = fieldSize.width;
        if (fieldOrigin.dx + menuWidth > screenWidth - horizontalMargin) {
          menuWidth = (screenWidth - horizontalMargin) - fieldOrigin.dx;
        }
        if (fieldOrigin.dx + menuWidth < horizontalMargin + 80) {
          // Field is near the right edge — shift the menu left so it stays
          // fully on screen.
          menuWidth = fieldSize.width;
        }
        menuWidth = menuWidth.clamp(120.0, screenWidth - 2 * horizontalMargin);

        // Left edge: prefer aligned with the field's left edge, but nudge
        // left if that would spill past the right margin.
        var menuLeft = fieldOrigin.dx;
        if (menuLeft + menuWidth > screenWidth - horizontalMargin) {
          menuLeft = (screenWidth - horizontalMargin) - menuWidth;
        }
        menuLeft = menuLeft.clamp(
          horizontalMargin,
          screenWidth - horizontalMargin - menuWidth,
        );

        // Top edge: prefer just below the field, but flip above if there's
        // not enough room below.
        final gap = 8.0;
        final belowTop = fieldBottom + gap;
        final spaceBelow =
            screenHeight - fieldBottom - gap - screenPadding.bottom;
        final menuMaxHeight = (spaceBelow).clamp(80.0, 200.0);
        var menuTop = belowTop;

        return Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _closeOverlay,
              child: const SizedBox.expand(),
            ),
            Positioned(
              left: menuLeft,
              top: menuTop,
              width: menuWidth,
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: menuMaxHeight),
                  child: _OtterDropdownMenu<T>(
                    items: widget.items,
                    value: widget.value,
                    tokens: tokens,
                    isDark: isDark,
                    isExpanded: widget.isExpanded,
                    onSelect: (selected) {
                      _closeOverlay();
                      widget.onChanged?.call(selected);
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_overlayEntry!);
    setState(() => _isOpen = true);
  }

  void _closeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (mounted) setState(() => _isOpen = false);
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final currentLabel = _labelFor(widget.value) ?? widget.hintText ?? '';
    final hasValue = widget.value != null;

    if (widget.inline) {
      return GestureDetector(
        key: _fieldKey,
        behavior: HitTestBehavior.opaque,
        onTap: _toggleOverlay,
        child: Row(
          mainAxisSize: widget.isExpanded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (widget.isExpanded)
              Expanded(
                child: Text(
                  currentLabel,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: hasValue
                        ? tokens.onSurface
                        : tokens.onSurfaceVariant,
                    fontSize: AppFontSize.medium,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              Text(
                currentLabel,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: hasValue ? tokens.onSurface : tokens.onSurfaceVariant,
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(width: 4),
            Icon(
              _isOpen
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: tokens.primary,
              size: 22,
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      key: _fieldKey,
      behavior: HitTestBehavior.opaque,
      onTap: _toggleOverlay,
      child: _buildFormField(context, currentLabel, tokens),
    );
  }

  Widget _buildFormField(
    BuildContext context,
    String currentLabel,
    OtterTokens tokens,
  ) {
    final hasValue = widget.value != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: widget.fillColor ?? tokens.surface,
        borderRadius: BorderRadius.circular(10),
        boxShadow: widget.boxShadow,
        border: Border.all(
          color:
              widget.borderColor ??
              (_isOpen
                  ? tokens.primary
                  : tokens.outlineVariant.withValues(alpha: 0.75)),
          width: widget.borderWidth ?? 1.5,
        ),
      ),
      child: Row(
        children: [
          if (widget.prefixIcon != null) ...[
            Icon(widget.prefixIcon, size: 18, color: tokens.primary),
            const SizedBox(width: 10),
          ],
          if (widget.labelText != null) ...[
            Text(
              widget.labelText!,
              style: TextStyle(
                color: tokens.onSurfaceVariant,
                fontSize: AppFontSize.medium,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              currentLabel.isEmpty ? (widget.hintText ?? '') : currentLabel,
              style: TextStyle(
                color: hasValue
                    ? tokens.onSurface
                    : tokens.onSurfaceVariant.withValues(alpha: 0.6),
                fontSize: AppFontSize.medium,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            _isOpen
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            color: tokens.primary,
            size: 18,
          ),
        ],
      ),
    );
  }
}

/// A popup action menu styled for the Otter (Ethereal Drift) design system.
///
/// Same visual language as [OtterDropdownField]'s floating card: a rounded
/// lighter surface, theme outline, clear separators and a check on the active
/// item. Drop-in replacement for `PopupMenuButton` call sites.
class OtterActionMenu extends StatefulWidget {
  final List<OtterActionMenuAction> actions;
  final String? selectedValue;
  final IconData icon;
  final Color? iconColor;
  final double iconSize;
  final String? tooltip;

  const OtterActionMenu({
    super.key,
    required this.actions,
    this.selectedValue,
    this.icon = Icons.more_vert,
    this.iconColor,
    this.iconSize = 20,
    this.tooltip,
  });

  @override
  State<OtterActionMenu> createState() => _OtterActionMenuState();
}

class _OtterActionMenuState extends State<OtterActionMenu> {
  final GlobalKey _triggerKey = GlobalKey();
  OverlayEntry? _overlayEntry;
  bool _isOpen = false;

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      _open();
    }
  }

  void _open() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final renderBox =
        _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final triggerOrigin = renderBox.localToGlobal(Offset.zero);
    final triggerSize = renderBox.size;
    final triggerBottom = triggerOrigin.dy + triggerSize.height;
    final tokens = OtterTokens.of(context);
    final screenPadding = MediaQuery.of(context).padding;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        final mq = MediaQuery.of(overlayContext);
        final screenWidth = mq.size.width;
        final screenHeight = mq.size.height;

        final menuWidth = 180.0;
        // Prefer anchoring to the trigger's right edge, keep it on-screen.
        var menuLeft = triggerOrigin.dx + triggerSize.width - menuWidth;
        menuLeft = menuLeft.clamp(16.0, screenWidth - menuWidth - 16.0);

        final gap = 6.0;
        final spaceBelow =
            screenHeight - triggerBottom - gap - screenPadding.bottom;
        final menuMaxHeight = spaceBelow.clamp(80.0, 240.0);
        final menuTop = triggerBottom + gap;

        return Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: const SizedBox.expand(),
            ),
            Positioned(
              left: menuLeft,
              top: menuTop,
              width: menuWidth,
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: menuMaxHeight),
                  child: _OtterMenuActionCard(
                    actions: widget.actions,
                    selectedValue: widget.selectedValue,
                    tokens: tokens,
                    onSelect: (value) {
                      _close();
                      for (final action in widget.actions) {
                        if (action.value == value) {
                          action.onTap?.call();
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_overlayEntry!);
    setState(() => _isOpen = true);
  }

  void _close() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    if (mounted) setState(() => _isOpen = false);
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = OtterTokens.of(context);
    return IconButton(
      key: _triggerKey,
      tooltip: widget.tooltip,
      onPressed: _toggle,
      icon: Icon(
        widget.icon,
        size: widget.iconSize,
        color: widget.iconColor ?? tokens.onSurfaceVariant,
      ),
    );
  }
}

/// One selectable action inside [OtterActionMenu].
class OtterActionMenuAction {
  final String value;
  final String label;
  final IconData? icon;
  final bool destructive;
  final VoidCallback? onTap;

  const OtterActionMenuAction({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
    this.onTap,
  });
}

class _OtterMenuActionCard extends StatefulWidget {
  final List<OtterActionMenuAction> actions;
  final String? selectedValue;
  final OtterTokens tokens;
  final ValueChanged<String> onSelect;

  const _OtterMenuActionCard({
    required this.actions,
    required this.selectedValue,
    required this.tokens,
    required this.onSelect,
  });

  @override
  State<_OtterMenuActionCard> createState() => _OtterMenuActionCardState();
}

class _OtterMenuActionCardState extends State<_OtterMenuActionCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final menuSurface = Color.alphaBlend(
      t.primary.withValues(alpha: 0.10),
      t.surfaceContainerHighest,
    );
    return FadeTransition(
      opacity: _controller,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.95, end: 1).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
        ),
        alignment: Alignment.topRight,
        child: Container(
          decoration: BoxDecoration(
            color: menuSurface,
            borderRadius: BorderRadius.circular(kDriftRadiusLg),
            border: Border.all(color: t.outline, width: 1),
            boxShadow: [
              BoxShadow(
                color: t.warmShadowStrong,
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: widget.actions.length,
            separatorBuilder: (context, index) => Divider(
              height: 1,
              thickness: 1,
              color: t.primary.withValues(alpha: 0.45),
            ),
            itemBuilder: (context, index) {
              final action = widget.actions[index];
              final isSelected = action.value == widget.selectedValue;
              final color = action.destructive ? t.error : t.onSurface;
              return PressableScale(
                onTap: () => widget.onSelect(action.value),
                pressedScale: 0.98,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      if (action.icon != null) ...[
                        Icon(action.icon, size: 16, color: color),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          action.label,
                          style: TextStyle(
                            color: color,
                            fontSize: AppFontSize.medium,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isSelected) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.check_rounded, color: t.primary, size: 16),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The floating menu card that appears below the field.
class _OtterDropdownMenu<T> extends StatefulWidget {
  final List<DropdownMenuItem<T>> items;
  final T? value;
  final OtterTokens tokens;
  final bool isDark;
  final bool isExpanded;
  final ValueChanged<T?> onSelect;

  const _OtterDropdownMenu({
    required this.items,
    required this.value,
    required this.tokens,
    required this.isDark,
    required this.isExpanded,
    required this.onSelect,
  });

  @override
  State<_OtterDropdownMenu<T>> createState() => _OtterDropdownMenuState<T>();
}

class _OtterDropdownMenuState<T> extends State<_OtterDropdownMenu<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final menuSurface = Color.alphaBlend(
      t.primary.withValues(alpha: 0.10),
      t.surfaceContainerHighest,
    );
    return FadeTransition(
      opacity: _controller,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.95, end: 1).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
        ),
        alignment: Alignment.topLeft,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: menuSurface,
            borderRadius: BorderRadius.circular(kDriftRadiusLg),
            border: Border.all(color: t.outline, width: 1),
            boxShadow: [
              BoxShadow(
                color: t.warmShadowStrong,
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: widget.items.length,
            separatorBuilder: (context, index) => Divider(
              height: 1,
              thickness: 1,
              indent: 14,
              endIndent: 14,
              color: t.primary.withValues(alpha: 0.45),
            ),
            itemBuilder: (context, index) {
              final item = widget.items[index];
              final isSelected = item.value == widget.value;
              return PressableScale(
                onTap: () => widget.onSelect(item.value),
                pressedScale: 0.98,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: t.onSurface,
                      fontSize: AppFontSize.medium,
                      fontWeight: FontWeight.w500,
                    ),
                    child: IconTheme(
                      data: IconThemeData(color: t.onSurface, size: 16),
                      child: Row(
                        children: [
                          Expanded(child: item.child),
                          if (isSelected) ...[
                            const SizedBox(width: 8),
                            Icon(
                              Icons.check_rounded,
                              color: t.primary,
                              size: 16,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
