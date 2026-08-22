import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'dreamy_colors.dart';

/// Renders chat bubble text with optional Markdown formatting.
///
/// Plain text (no Markdown syntax) renders identically to a [Text] widget with
/// the same style so existing bubble appearance is preserved. When the text
/// contains Markdown, the [MarkdownBody] renderer takes over. Text is always
/// selectable so users can long-press and copy conversation content.
class MarkdownMessageText extends StatelessWidget {
  final String text;
  final Color color;
  final double fontSize;
  final double height;
  final TextDecoration? decoration;
  final bool selectable;

  const MarkdownMessageText({
    super.key,
    required this.text,
    required this.color,
    this.fontSize = 16,
    this.height = 1.5,
    this.decoration,
    this.selectable = true,
  });

  static final RegExp _markdownHint = RegExp(
    r'(\*\*|__|[*_]|`|~~|#{1,6}\s|>\s|\[[^\]]*\]\([^)]*\)|^[-*+]\s|\n\s*\n)',
  );

  bool get _hasMarkdown => _markdownHint.hasMatch(text);

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: color,
      fontSize: fontSize,
      height: height,
      decoration: decoration,
    );
    final isLight = DreamyColors.isLight(context) ||
        DreamyColors.isOtterLight(context) ||
        DreamyColors.isRetro(context);

    if (!_hasMarkdown || decoration != null) {
      final child = Text(text, style: style);
      if (!selectable) return child;
      return SelectionArea(child: child);
    }

    final body = MarkdownBody(
      data: text,
      selectable: selectable,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet(
        p: style,
        strong: style.copyWith(fontWeight: FontWeight.w700),
        em: style.copyWith(fontStyle: FontStyle.italic),
        del: style.copyWith(decoration: TextDecoration.lineThrough),
        a: style.copyWith(
          color: DreamyColors.brand(context),
          decoration: TextDecoration.underline,
        ),
        code: style.copyWith(
          fontFamily: 'monospace',
          fontSize: fontSize * 0.92,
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
            left: BorderSide(
              color: color.withValues(alpha: 0.35),
              width: 3,
            ),
          ),
        ),
        blockquotePadding: const EdgeInsets.only(left: 10),
        h1: style.copyWith(fontSize: fontSize * 1.3, fontWeight: FontWeight.w700),
        h2: style.copyWith(fontSize: fontSize * 1.2, fontWeight: FontWeight.w700),
        h3: style.copyWith(fontSize: fontSize * 1.1, fontWeight: FontWeight.w700),
        h4: style.copyWith(fontSize: fontSize * 1.05, fontWeight: FontWeight.w700),
        h5: style.copyWith(fontSize: fontSize * 1.02, fontWeight: FontWeight.w700),
        h6: style,
        listBullet: style,
        listBulletPadding: const EdgeInsets.only(right: 6),
        listIndent: 18,
        horizontalRuleDecoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: color.withValues(alpha: 0.25),
              width: 1,
            ),
          ),
        ),
      ),
    );

    if (!selectable) return body;
    return SelectionArea(child: body);
  }
}
