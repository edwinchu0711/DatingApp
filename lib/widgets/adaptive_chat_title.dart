import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

class AdaptiveChatTitle extends StatelessWidget {
  final String title;
  const AdaptiveChatTitle({super.key, required this.title});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style =
          Theme.of(context).textTheme.titleMedium ??
          const TextStyle(fontSize: AppFontSize.medium);
      final original = AppFontSize.resolve(style.fontSize);
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        maxLines: 1,
        textScaler: MediaQuery.textScalerOf(context),
      );
      var size = original;
      while (true) {
        painter.text = TextSpan(
          text: title,
          style: style.copyWith(fontSize: size),
        );
        painter.layout();
        if (painter.width <= constraints.maxWidth || size == AppFontSize.small) {
          break;
        }
        size = size == AppFontSize.large ? AppFontSize.medium : AppFontSize.small;
      }
      painter.dispose();
      return Text(
        title,
        style: style.copyWith(fontSize: size),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    },
  );
}
