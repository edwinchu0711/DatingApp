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
    final prefix = RegExp(r'^(鮮明特質|近期情境|目前情境|興趣|價值觀|個性|未來規劃|未來)\s*[：:]\s*');
    for (final reason in widget.reasons) {
      final cleaned = reason.trim().replaceFirst(prefix, '').trim();
      if (cleaned.isNotEmpty && !values.contains(cleaned)) {
        values.add(cleaned);
      }
      if (values.length == 4) break;
    }
    return values;
  }

  void _submit() {
    Navigator.pop(context, _selected.toList());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: DreamyColors.surface(context),
      title: const Text('願意告訴阿月原因嗎？'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '原因只會用來改善之後的推薦，不會轉述給對方。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_options.isEmpty)
              Text(
                '目前沒有可勾選的候選人特質，也可以直接婉拒。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ..._options.map(
              (option) => CheckboxListTile(
                value: _selected.contains(option),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(option),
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
        ElevatedButton(onPressed: _submit, child: const Text('確認婉拒')),
      ],
    );
  }
}
