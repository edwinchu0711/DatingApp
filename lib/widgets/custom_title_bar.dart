import 'dart:async';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class CustomTitleBar extends StatefulWidget {
  final String title;
  final bool showTitle;

  const CustomTitleBar({
    super.key,
    this.title = 'Folks',
    this.showTitle = true,
  });

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends State<CustomTitleBar> with WindowListener {
  static const double _height = 32;

  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_checkMaximized());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _checkMaximized() async {
    final isMaximized = await windowManager.isMaximized();
    if (!mounted) return;
    setState(() => _isMaximized = isMaximized);
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  Widget _buildRestoreIcon({required Color color, required Color background}) {
    return SizedBox(
      width: 12,
      height: 12,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(1.5),
                border: Border.all(color: color, width: 1.2),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            child: Container(
              width: 8,
              height: 8,
              color: background,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(1.5),
                  border: Border.all(color: color, width: 1.2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final background = theme.scaffoldBackgroundColor;
    final iconColor = colorScheme.onSurface.withValues(alpha: 0.78);
    final titleColor = colorScheme.onSurfaceVariant;
    final hoverColor = colorScheme.surfaceContainerHighest;
    final closeHoverColor = colorScheme.error;

    return Material(
      color: background,
      child: SizedBox(
        height: _height,
        child: Row(
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: widget.showTitle
                      ? Text(
                          widget.title,
                          style: TextStyle(
                            color: titleColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            Row(
              children: [
                _WindowControlBtn(
                  tooltip: '最小化',
                  icon: Icons.remove,
                  iconSize: 20,
                  onPressed: windowManager.minimize,
                  hoverColor: hoverColor,
                  iconColor: iconColor,
                ),
                _WindowControlBtn(
                  tooltip: _isMaximized ? '還原' : '最大化',
                  icon: _isMaximized ? null : Icons.crop_square,
                  customIcon: _isMaximized
                      ? _buildRestoreIcon(
                          color: iconColor,
                          background: background,
                        )
                      : null,
                  iconSize: 14,
                  onPressed: () async {
                    if (_isMaximized) {
                      await windowManager.unmaximize();
                    } else {
                      await windowManager.maximize();
                    }
                  },
                  hoverColor: hoverColor,
                  iconColor: iconColor,
                ),
                _WindowControlBtn(
                  tooltip: '關閉',
                  icon: Icons.close,
                  onPressed: windowManager.close,
                  hoverColor: closeHoverColor,
                  hoverIconColor: colorScheme.onError,
                  iconColor: iconColor,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WindowControlBtn extends StatefulWidget {
  final String tooltip;
  final IconData? icon;
  final Widget? customIcon;
  final double iconSize;
  final VoidCallback onPressed;
  final Color hoverColor;
  final Color iconColor;
  final Color? hoverIconColor;

  const _WindowControlBtn({
    required this.tooltip,
    this.icon,
    this.customIcon,
    this.iconSize = 16,
    required this.onPressed,
    required this.hoverColor,
    required this.iconColor,
    this.hoverIconColor,
  });

  @override
  State<_WindowControlBtn> createState() => _WindowControlBtnState();
}

class _WindowControlBtnState extends State<_WindowControlBtn> {
  static const double _height = 32;
  static const double _width = 46;

  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final iconColor = _isHovering && widget.hoverIconColor != null
        ? widget.hoverIconColor!
        : widget.iconColor;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovering = true),
        onExit: (_) => setState(() => _isHovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: SizedBox(
            width: _width,
            height: _height,
            child: ColoredBox(
              color: _isHovering ? widget.hoverColor : Colors.transparent,
              child: Center(
                child:
                    widget.customIcon ??
                    (widget.icon == null
                        ? const SizedBox.shrink()
                        : Icon(
                            widget.icon,
                            size: widget.iconSize,
                            color: iconColor,
                          )),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
