import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

class CustomTitleBar extends StatelessWidget {
  final String title;
  final bool showTitle;

  const CustomTitleBar({
    super.key,
    this.title = 'Folks',
    this.showTitle = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final titleColor = colorScheme.onSurfaceVariant;

    return WindowCaption(
      brightness: theme.brightness,
      backgroundColor: theme.scaffoldBackgroundColor,
      title: showTitle
          ? Text(
              title,
              style: TextStyle(
                color: titleColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
