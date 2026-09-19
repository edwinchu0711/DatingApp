import 'package:flutter/material.dart';
import 'custom_widgets/dreamy_colors.dart';

/// A compact, theme-aware business warning shared by text and voice entrypoints.
class AgentQuotaWarningDialog extends StatelessWidget {
  const AgentQuotaWarningDialog({
    super.key,
    required this.message,
    required this.exhausted,
  });

  final String message;
  final bool exhausted;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: DreamyColors.surface(context),
    surfaceTintColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 336),
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: BorderSide(
        color: DreamyColors.border(context).withValues(alpha: 0.55),
      ),
    ),
    titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
    contentPadding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
    actionsPadding: const EdgeInsets.fromLTRB(22, 14, 22, 20),
    title: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: DreamyColors.primaryContainer(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            exhausted
                ? Icons.hourglass_empty_rounded
                : Icons.info_outline_rounded,
            color: DreamyColors.onPrimaryContainer(context),
            size: 21,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            exhausted ? 'Agent 額度不足' : '暫時無法確認額度',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: DreamyColors.textPrimaryColor(context),
            ),
          ),
        ),
      ],
    ),
    content: Text(
      exhausted ? '請至設定中的「Agent額度」查看用量與每日補充時間。' : message,
      style: TextStyle(
        fontSize: 14,
        height: 1.6,
        color: DreamyColors.textSubColor(context),
      ),
    ),
    actions: [
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: () => Navigator.pop(context),
          style: FilledButton.styleFrom(
            backgroundColor: DreamyColors.brand(context),
            foregroundColor: DreamyColors.brandForeground(context),
            minimumSize: const Size(0, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: const Text('確定'),
        ),
      ),
    ],
  );
}
