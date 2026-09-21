import 'package:flutter/material.dart';

class VoiceDatePlanCards extends StatelessWidget {
  const VoiceDatePlanCards({
    super.key,
    required this.options,
    required this.onSelect,
  });
  final List<Map<String, dynamic>> options;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, option) in options.take(3).indexed)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '方案 ${index + 1} · ${option['title'] ?? ''}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (option['date'] != null)
                  Text('${option['date']} ${option['start_time'] ?? ''}–${option['end_time'] ?? ''}'),
                for (final key in [
                  'address',
                  'cost',
                  'transport',
                  'opening_hours',
                  'availability',
                  'reason',
                ])
                  if ('${option[key] ?? ''}'.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${option[key]}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                if (option['preferences'] is List &&
                    (option['preferences'] as List).isNotEmpty)
                  Text(
                    '採用的長期偏好：${(option['preferences'] as List).whereType<Map>().map((p) => '${p['stance'] == 'avoid'
                        ? '避免'
                        : p['stance'] == 'dislike'
                        ? '不喜歡'
                        : p['stance'] == 'require'
                        ? '需要'
                        : '喜歡'}${p['label']}').join('、')}',
                  ),
                Text(
                  '${option['source'] ?? ''} · ${option['checked_at'] ?? ''}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                TextButton(
                  key: ValueKey('voice_plan_select_$index'),
                  onPressed: () => onSelect('${option['plan_ref']}'),
                  child: const Text('選這個方案'),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
