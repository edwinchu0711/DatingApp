import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_visible_choice_registry.dart';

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
    _scheduleRegistrationSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleRegistrationSync();
  }

  @override
  void didUpdateWidget(covariant ChatChoiceControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawChoice != widget.rawChoice ||
        oldWidget.onSelected != widget.onSelected ||
        oldWidget.processing != widget.processing) {
      _scheduleExpiry();
      _scheduleRegistrationSync();
    }
  }

  void _scheduleRegistrationSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncRegistration());
  }

  void _syncRegistration() {
    if (!mounted) return;
    final choice = _choice;
    if (choice == null ||
        choice.hubOnly ||
        choice.state != 'pending' ||
        choice.isExpired ||
        widget.processing ||
        widget.onSelected == null) {
      AppVoiceVisibleChoiceRegistry.instance.unregister(this);
      return;
    }
    AppVoiceVisibleChoiceRegistry.instance.register(
      this,
      choiceId: choice.id,
      title: choice.display?['title'] ?? '目前待確認操作',
      confirmLabel: choice.confirmLabel,
      cancelLabel: choice.cancelLabel,
      isCurrentRoute: () =>
          mounted && (ModalRoute.of(context)?.isCurrent ?? true),
      isVisible: _isVisibleOnScreen,
      isAvailable: () {
        final current = _choice;
        return mounted &&
            !widget.processing &&
            current?.id == choice.id &&
            current?.state == 'pending' &&
            current?.isExpired == false &&
            widget.onSelected != null;
      },
      onSelected: (choiceId, action) async {
        final current = _choice;
        if (!mounted ||
            current?.id != choiceId ||
            current?.state != 'pending' ||
            current?.isExpired != false ||
            widget.onSelected == null) {
          throw StateError('choice_not_available');
        }
        await widget.onSelected!(choiceId, action);
      },
    );
  }

  bool _isVisibleOnScreen() {
    if (!mounted) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final topLeft = box.localToGlobal(Offset.zero);
    final rect = topLeft & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context));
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
        if (mounted) {
          setState(() {});
          _syncRegistration();
        }
      });
      return;
    }
    _expiryTimer = Timer(remaining, () {
      if (mounted) {
        setState(() {});
        _syncRegistration();
      }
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
          final cancel = AppVoiceInteractionAnchor(
            anchorIds: <String>[
              'voice.choice.cancel',
              'voice.choice.${choice.id}.cancel',
            ],
            child: OutlinedButton(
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
            ),
          );
          final confirm = AppVoiceInteractionAnchor(
            anchorIds: <String>[
              'voice.choice.confirm',
              'voice.choice.${choice.id}.confirm',
            ],
            child: ElevatedButton(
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
            ),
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
    AppVoiceVisibleChoiceRegistry.instance.unregister(this);
    _expiryTimer?.cancel();
    super.dispose();
  }
}
