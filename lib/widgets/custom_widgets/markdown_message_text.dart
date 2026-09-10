import 'package:flutter/material.dart';
import '../../theme/app_typography.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../services/assistant_text_presentation.dart';
import 'dreamy_colors.dart';

/// Renders chat bubble text with optional Markdown formatting.
///
/// Assistant text uses one [MarkdownBody] throughout streaming and completion.
/// Other plain text retains its existing [Text] appearance. Selectable content
/// lets users long-press and copy conversation text.
class MarkdownMessageText extends StatelessWidget {
  final String text;
  final Color color;
  final double fontSize;
  final double height;
  final TextDecoration? decoration;
  final bool selectable;

  /// Keeps assistant text on one renderer from its first token through final.
  final bool assistant;

  const MarkdownMessageText({
    super.key,
    required this.text,
    required this.color,
    this.fontSize = AppFontSize.medium,
    this.height = 1.5,
    this.decoration,
    this.selectable = true,
    this.assistant = false,
  });

  static final RegExp _markdownHint = RegExp(
    r'(\*\*|__|[*_]|`|~~|#{1,6}\s|>\s|\[[^\]]*\]\([^)]*\)|^[-*+]\s|\n\s*\n)',
  );

  bool get _hasMarkdown => _markdownHint.hasMatch(text);

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: color,
      fontSize: AppFontSize.resolve(fontSize),
      height: assistant && height < 1.5 ? 1.5 : height,
      decoration: decoration,
    );
    final isLight =
        DreamyColors.isLight(context) ||
        DreamyColors.isOtterLight(context) ||
        DreamyColors.isRetro(context);

    if ((!assistant && !_hasMarkdown) || decoration != null) {
      final child = Text(text, style: style);
      if (!selectable) return child;
      return SelectionArea(child: child);
    }

    final body = MarkdownBody(
      data: assistant ? formatAssistantPresentation(text) : text,
      selectable: selectable,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet(
        p: style,
        pPadding: EdgeInsets.zero,
        blockSpacing: assistant ? 10 : 8,
        strong: style.copyWith(fontWeight: FontWeight.w700),
        em: style.copyWith(fontStyle: FontStyle.italic),
        del: style.copyWith(decoration: TextDecoration.lineThrough),
        a: style.copyWith(
          color: DreamyColors.brand(context),
          decoration: TextDecoration.underline,
        ),
        code: style.copyWith(
          fontFamily: 'monospace',
          fontSize: AppFontSize.small,
          backgroundColor: color.withValues(alpha: isLight ? 0.08 : 0.18),
        ),
        codeblockDecoration: BoxDecoration(
          color: color.withValues(alpha: isLight ? 0.06 : 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
        codeblockPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 8,
        ),
        blockquote: style.copyWith(
          color: color.withValues(alpha: 0.75),
          fontStyle: FontStyle.italic,
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: color.withValues(alpha: 0.35), width: 3),
          ),
        ),
        blockquotePadding: const EdgeInsets.only(left: 10),
        h1: style.copyWith(
          fontSize: AppFontSize.large,
          fontWeight: FontWeight.w700,
        ),
        h2: style.copyWith(
          fontSize: AppFontSize.large,
          fontWeight: FontWeight.w700,
        ),
        h3: style.copyWith(
          fontSize: AppFontSize.large,
          fontWeight: FontWeight.w700,
        ),
        h4: style.copyWith(
          fontSize: AppFontSize.medium,
          fontWeight: FontWeight.w700,
        ),
        h5: style.copyWith(
          fontSize: AppFontSize.medium,
          fontWeight: FontWeight.w700,
        ),
        h6: style,
        listBullet: style,
        listBulletPadding: const EdgeInsets.only(right: 6),
        listIndent: assistant ? 22 : 18,
        horizontalRuleDecoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: color.withValues(alpha: 0.25), width: 1),
          ),
        ),
      ),
    );

    if (!selectable) return body;
    return SelectionArea(child: body);
  }
}
