class AppVoiceDraft {
  const AppVoiceDraft({
    required this.summary,
    required this.prompt,
    required this.editable,
    required this.values,
    required this.changedFields,
  });

  final String summary;
  final String prompt;
  final bool editable;
  final Map<String, String> values;
  final Set<String> changedFields;

  static const labels = <String, String>{
    'contact_name': '對象',
    'message': '訊息內容',
    'target': '要修改的行程',
    'title': '行程名稱',
    'date': '日期',
    'start_time': '開始時間',
    'end_time': '結束時間',
    'location': '地點',
    'notes': '備註',
  };

  factory AppVoiceDraft.fromJson(Map<String, dynamic> json) => AppVoiceDraft(
    summary: json['summary']?.toString() ?? '',
    prompt: json['prompt']?.toString() ?? '',
    editable: json['editable'] == true,
    values: {
      if (json['values'] is Map)
        for (final entry in (json['values'] as Map).entries)
          if (labels.containsKey(entry.key) && entry.value is String)
            entry.key.toString(): entry.value as String,
    },
    changedFields: {
      if (json['changed_fields'] is List)
        for (final key in json['changed_fields'] as List)
          if (labels.containsKey(key)) key.toString(),
    },
  );
}

class AppVoiceNextStep {
  const AppVoiceNextStep(this.action, this.label);
  final String action;
  final String label;
}

List<AppVoiceNextStep> voiceNextSteps(String? code) => switch (code) {
  'agent_quota_exhausted' || 'agent_quota_unavailable' => const [
    AppVoiceNextStep('quota', '查看額度'),
    AppVoiceNextStep('calendar', '開啟行事曆'),
  ],
  'chat_cooldown' ||
  'risk_cooldown' ||
  'risk_blocked' ||
  'cooldown_active' ||
  'risk_unavailable' => const [
    AppVoiceNextStep('cooldown', '查看冷卻'),
    AppVoiceNextStep('delivery', '查看傳送結果'),
  ],
  'delivery_unknown' => const [AppVoiceNextStep('delivery', '查詢送達狀態')],
  'permission_denied' => const [AppVoiceNextStep('permissions', '調整語音權限')],
  _ => const [],
};
