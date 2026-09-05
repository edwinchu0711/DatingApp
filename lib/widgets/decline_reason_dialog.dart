import 'package:flutter/material.dart';

import 'custom_widgets.dart';

Future<List<String>?> showDeclineReasonDialog(
  BuildContext context, {
  required List<String> reasons,
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (context) => _DeclineReasonDialog(reasons: reasons),
  );
}

class _DeclineReasonDialog extends StatefulWidget {
  final List<String> reasons;

  const _DeclineReasonDialog({required this.reasons});

  @override
  State<_DeclineReasonDialog> createState() => _DeclineReasonDialogState();
}

class _DeclineReasonDialogState extends State<_DeclineReasonDialog> {
  final Set<String> _selected = {};

  List<String> get _options {
    final values = <String>[];
    for (final reason in widget.reasons) {
      if (reason.trim().isNotEmpty && !values.contains(reason)) {
        values.add(reason);
      }
    }
    return values;
  }

  String _optionLabel(String reason) => reason
      .trim()
      .replaceFirst(
        RegExp(r'^(鮮明特質|近期情境|目前情境|興趣|價值觀|個性|未來規劃|未來)\s*[：:]\s*'),
        '',
      )
      .trim();

  void _submit() {
    // Labels may omit a display prefix, but feedback receives the exact
    // selected options. Semantic normalization belongs to the server.
    Navigator.pop(context, _options.where(_selected.contains).toList());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: DreamyColors.surface(context),
      title: const Text('要記住這次婉拒的原因嗎？'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '勾選你不喜歡的特質或活動，阿月會記住並調整之後的推薦，不會轉述給對方。也可以只婉拒、不記錄。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_options.isEmpty)
              Text(
                '這張提案沒有可勾選的原因，你仍可只婉拒、不記錄。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ..._options.map(
              (option) => CheckboxListTile(
                value: _selected.contains(option),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(_optionLabel(option)),
                onChanged: (selected) {
                  setState(() {
                    if (selected == true) {
                      _selected.add(option);
                    } else {
                      _selected.remove(option);
                    }
                  });
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('先不拒絕'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, <String>[]),
          child: const Text('只婉拒，不記錄'),
        ),
        ElevatedButton(
          onPressed: _selected.isEmpty ? null : _submit,
          child: const Text('記錄原因並婉拒'),
        ),
      ],
    );
  }
}
