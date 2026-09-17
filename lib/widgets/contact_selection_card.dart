import 'dart:async';

import 'package:flutter/material.dart';

import 'custom_widgets/dreamy_colors.dart';

/// Public-Ayue identity selection. Selecting a person never sends an invite.
class ContactSelectionCard extends StatefulWidget {
  final Object? rawSelection;
  final String? processingActionId;
  final Future<void> Function(String actionId, String action)? onSelected;

  const ContactSelectionCard({
    super.key,
    required this.rawSelection,
    this.processingActionId,
    this.onSelected,
  });

  @override
  State<ContactSelectionCard> createState() => _ContactSelectionCardState();
}

class _ContactSelectionCardState extends State<ContactSelectionCard> {
  Timer? _expiryTimer;
  bool _expiredByTimer = false;

  Map<String, dynamic>? get _selection {
    if (widget.rawSelection is! Map) return null;
    final value = Map<String, dynamic>.from(widget.rawSelection as Map);
    if ((value['id']?.toString().trim() ?? '').isEmpty) return null;
    return value;
  }

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didUpdateWidget(covariant ContactSelectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawSelection != widget.rawSelection) _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    _expiredByTimer = false;
    final selection = _selection;
    final expiresAt = (selection?['expires_at'] as num?)?.toDouble() ?? 0;
    if (selection?['state'] != 'pending' || expiresAt <= 0) return;
    final remaining = Duration(
      milliseconds: ((expiresAt * 1000) - DateTime.now().millisecondsSinceEpoch)
          .round(),
    );
    if (remaining <= Duration.zero) return;
    _expiryTimer = Timer(remaining, () {
      if (mounted) setState(() => _expiredByTimer = true);
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selection = _selection;
    if (selection == null) return const SizedBox.shrink();
    final state = selection['state']?.toString() ?? 'failed';
    final expiresAt = (selection['expires_at'] as num?)?.toDouble() ?? 0;
    final expired =
        _expiredByTimer ||
        state == 'expired' ||
        (state == 'pending' &&
            expiresAt > 0 &&
            expiresAt <= DateTime.now().millisecondsSinceEpoch / 1000);
    final enabled = state == 'pending' && !expired && widget.onSelected != null;
    final candidates = selection['candidates'] is List
        ? (selection['candidates'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : const <Map<String, dynamic>>[];
    final status = expired
        ? '這張人選卡已逾期'
        : switch (state) {
            'selected' => '已確認人選',
            'none_selected' => '已選擇：都不是',
            'superseded' => '已由後續對話取代',
            _ => '',
          };
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DreamyColors.brand(context).withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DreamyColors.brand(context).withValues(alpha: 0.24),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('確認邀請對象', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              for (final candidate in candidates) ...[
                _CandidateRow(
                  candidate: candidate,
                  enabled: enabled,
                  processing:
                      widget.processingActionId ==
                      candidate['action_id']?.toString(),
                  onSelected: widget.onSelected,
                ),
                const SizedBox(height: 7),
              ],
              if (enabled)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: widget.processingActionId != null
                            ? null
                            : () => widget.onSelected!(
                                selection['id'].toString(),
                                'cancel',
                              ),
                        child: const Text('都不是'),
                      ),
                    ),
                    if (selection['has_more'] == true) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: widget.processingActionId != null
                              ? null
                              : () => widget.onSelected!(
                                  selection['id'].toString(),
                                  'more',
                                ),
                          child: const Text('查看更多'),
                        ),
                      ),
                    ],
                  ],
                ),
              if (status.isNotEmpty)
                Text(
                  status,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: DreamyColors.textSubColor(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  final Map<String, dynamic> candidate;
  final bool enabled;
  final bool processing;
  final Future<void> Function(String actionId, String action)? onSelected;

  const _CandidateRow({
    required this.candidate,
    required this.enabled,
    required this.processing,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final name = candidate['display_name']?.toString().trim() ?? '';
    final actionId = candidate['action_id']?.toString().trim() ?? '';
    final initial = name.characters.isEmpty ? '？' : name.characters.first;
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: DreamyColors.brand(context).withValues(alpha: 0.18),
          child: Text(initial),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: !enabled || processing || actionId.isEmpty
              ? null
              : () => onSelected!(actionId, 'confirm'),
          child: Text(processing ? '確認中…' : '是這位'),
        ),
      ],
    );
  }
}
