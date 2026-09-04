import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';

/// Confirmation controls rendered inside an ordinary AI chat bubble.
class ChatChoiceControls extends StatefulWidget {
  final Object? rawChoice;
  final bool processing;
  final Future<void> Function(String choiceId, String action)? onSelected;

  const ChatChoiceControls({
    super.key,
    required this.rawChoice,
    this.processing = false,
    this.onSelected,
  });

  @override
  State<ChatChoiceControls> createState() => _ChatChoiceControlsState();
}

class _ChatChoiceControlsState extends State<ChatChoiceControls> {
  Timer? _expiryTimer;

  AyueChatChoice? get _choice => AyueChatChoice.tryParse(widget.rawChoice);

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didUpdateWidget(covariant ChatChoiceControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawChoice != widget.rawChoice) _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final choice = _choice;
    if (choice == null || choice.state != 'pending' || choice.expiresAt <= 0) {
      return;
    }
    final remaining = Duration(
      milliseconds:
          ((choice.expiresAt * 1000) - DateTime.now().millisecondsSinceEpoch)
              .round(),
    );
    if (remaining <= Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    _expiryTimer = Timer(remaining, () {
      if (mounted) setState(() {});
    });
  }

  String _statusLabel(AyueChatChoice choice) {
    if (choice.isExpired) return '此選擇已逾期';
    switch (choice.state) {
      case 'confirmed':
        return '已選擇：${choice.confirmLabel}';
      case 'cancelled':
        return '已選擇：${choice.cancelLabel}';
      case 'auto_cancelled':
        return '已自動取消';
      case 'superseded':
        return '已由新的確認取代';
      case 'failed':
        return choice.selected == 'confirm' ? '確認未完成' : '處理未完成';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final choice = _choice;
    if (choice == null) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final useCompactButtons = MediaQuery.sizeOf(context).width < 600;

    if (widget.processing ||
        (choice.state == 'pending' && choice.selected != null)) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 7),
            Text('處理中…', style: textTheme.bodySmall?.copyWith(color: muted)),
          ],
        ),
      );
    }

    if (choice.state != 'pending' || choice.isExpired) {
      final label = _statusLabel(choice);
      return label.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                label,
                style: textTheme.bodySmall?.copyWith(color: muted),
              ),
            );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cancel = OutlinedButton(
            style: useCompactButtons
                ? OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )
                : null,
            onPressed: widget.onSelected == null
                ? null
                : () => widget.onSelected!(choice.id, 'cancel'),
            child: Text(choice.cancelLabel),
          );
          final confirm = ElevatedButton(
            style: useCompactButtons
                ? ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )
                : null,
            onPressed: widget.onSelected == null
                ? null
                : () => widget.onSelected!(choice.id, 'confirm'),
            child: Text(choice.confirmLabel),
          );
          final shouldWrap =
              constraints.maxWidth < 180 ||
              MediaQuery.textScalerOf(context).scale(14) > 20;
          if (shouldWrap) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [cancel, const SizedBox(height: 6), confirm],
            );
          }
          return Row(
            children: [
              Expanded(child: cancel),
              const SizedBox(width: 8),
              Expanded(child: confirm),
            ],
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }
}
