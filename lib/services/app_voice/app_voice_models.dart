import 'dart:convert';
import 'dart:typed_data';
import 'app_voice_capabilities.dart';
import 'app_voice_draft.dart';

/// The local identity never crosses the voice socket. Only ref + safe fields do.
class AppVoiceTarget {
  const AppVoiceTarget({
    required this.key,
    required this.kind,
    required this.label,
    required this.localId,
    this.revision,
    this.attributes = const {},
    this.ref = '',
    this.namespace = '',
    this.actions = const [],
  });
  final String key, kind, label, localId, ref, namespace;
  final int? revision;
  final Map<String, dynamic> attributes;
  final List<String> actions;
  String get permission => appVoiceTargetPermissions[kind] ?? 'screen_read';
  AppVoiceTarget withRef(String value) => AppVoiceTarget(
    key: key,
    kind: kind,
    label: label,
    localId: localId,
    revision: revision,
    attributes: attributes,
    ref: value,
    namespace: namespace,
    actions: actions,
  );
  Map<String, dynamic> toJson() => {
    'ref': ref,
    'kind': kind,
    'label': label,
    'permission': permission,
    'attributes': attributes,
    'actions': actions,
  };
}

enum AppVoicePhase { idle, connecting, listening, processing, speaking, failed }

class AppVoicePageContext {
  final String scope;
  final int revision;
  final int mediaCount;
  final bool canPublish;
  final Map<String, bool> permissions;
  final Map<String, dynamic> featureStatus;
  final Map<String, dynamic> voiceConfig;
  final Map<String, dynamic> screen;

  const AppVoicePageContext({
    this.scope = 'global',
    this.revision = 0,
    this.mediaCount = 0,
    this.canPublish = false,
    this.permissions = const <String, bool>{},
    this.featureStatus = const <String, dynamic>{},
    this.voiceConfig = const <String, dynamic>{},
    this.screen = const <String, dynamic>{},
  });

  AppVoicePageContext withRuntime({
    required Map<String, bool> permissions,
    required Map<String, dynamic> featureStatus,
    required Map<String, dynamic> voiceConfig,
  }) => AppVoicePageContext(
    scope: scope,
    revision: revision,
    mediaCount: mediaCount,
    canPublish: canPublish,
    permissions: permissions,
    featureStatus: featureStatus,
    voiceConfig: voiceConfig,
    screen: screen,
  );

  bool _allowsAction(dynamic name) {
    if (name is! String || !appVoiceActionPermissions.containsKey(name)) {
      return false;
    }
    final List<String?> required =
        appVoiceTargetActionPermissions[name] ??
        <String?>[appVoiceActionPermissions[name]];
    return required.every((key) => key == null || permissions[key] == true);
  }

  Map<String, dynamic> _safeScreenContent(dynamic value) {
    if (value is! Map) return const <String, dynamic>{};
    final raw = Map<String, dynamic>.from(value);
    final kind = raw['kind']?.toString().trim() ?? '';
    final contentPermission =
        raw['content_permission']?.toString().trim() ??
        raw['permission']?.toString().trim() ??
        '';
    final rawItems = raw['items'];
    final rawItemCount = raw['item_count'];
    final itemCount = rawItemCount is num
        ? rawItemCount.toInt().clamp(0, 10000)
        : rawItems is List
        ? rawItems.length
        : 0;
    if (contentPermission.isNotEmpty &&
        permissions[contentPermission] != true) {
      return <String, dynamic>{
        if (kind.isNotEmpty) 'kind': kind,
        'content_permission': contentPermission,
        'redacted': true,
        'item_count': itemCount,
      };
    }

    const allowedKeys = <String>{
      'role',
      'speaker',
      'text',
      'title',
      'summary',
      'date',
      'start_time',
      'end_time',
      'location',
      'source_type',
      'status',
      'stage',
      'progress_percent',
      'timestamp',
    };
    const longTextKeys = <String>{'text', 'summary'};
    final safeItems = <Map<String, dynamic>>[];
    for (final rawItem in (rawItems is List ? rawItems.take(20) : const [])) {
      if (rawItem is! Map) continue;
      final safeItem = <String, dynamic>{};
      for (final key in allowedKeys) {
        if (!rawItem.containsKey(key)) continue;
        final itemValue = rawItem[key];
        if (key == 'progress_percent') {
          final progress = itemValue is num
              ? itemValue.toInt()
              : int.tryParse(itemValue?.toString() ?? '');
          if (progress != null) {
            safeItem[key] = progress.clamp(0, 100);
          }
          continue;
        }
        final text = itemValue?.toString().trim() ?? '';
        if (text.isEmpty) continue;
        safeItem[key] = text.substring(
          0,
          text.length > (longTextKeys.contains(key) ? 500 : 160)
              ? (longTextKeys.contains(key) ? 500 : 160)
              : text.length,
        );
      }
      if (safeItem.isNotEmpty) safeItems.add(safeItem);
    }
    final safe = <String, dynamic>{
      if (kind.isNotEmpty) 'kind': kind,
      if (contentPermission.isNotEmpty) 'content_permission': contentPermission,
      if (raw['title']?.toString().trim().isNotEmpty == true)
        'title': raw['title'].toString().trim().substring(
          0,
          raw['title'].toString().trim().length > 160
              ? 160
              : raw['title'].toString().trim().length,
        ),
      'item_count': itemCount,
      'truncated':
          raw['truncated'] == true ||
          (rawItems is List && rawItems.length > safeItems.length),
      'items': safeItems,
      'recommendations': [
        for (final item
            in (raw['recommendations'] is List
                    ? raw['recommendations'] as List
                    : const [])
                .take(12))
          if (item is Map)
            {
              for (final key in const ['name', 'category', 'address_summary'])
                key: (item[key]?.toString() ?? '').substring(
                  0,
                  (item[key]?.toString() ?? '').length.clamp(0, 180),
                ),
            },
      ],
    };
    while (jsonEncode(safe).length > 8000 && safeItems.isNotEmpty) {
      safeItems.removeLast();
    }
    return safe;
  }

  Map<String, dynamic> toJson() {
    final items = [
      for (final item in (screen['items'] as List? ?? const []))
        if (item is Map && permissions[item['permission']] == true)
          {
            ...Map<String, dynamic>.from(item),
            'actions': [
              for (final name in item['actions'] as List? ?? const [])
                if (_allowsAction(name)) name,
            ],
          },
    ];
    final screenPayload = Map<String, dynamic>.from(screen);
    screenPayload['items'] = items;
    screenPayload['selected_ref'] =
        items.any((e) => e['ref'] == screen['selected_ref'])
        ? screen['selected_ref']
        : '';
    screenPayload['available_actions'] = [
      for (final name in screen['available_actions'] as List? ?? const [])
        if (_allowsAction(name)) name,
    ];
    final content = _safeScreenContent(screen['content']);
    if (content.isEmpty) {
      screenPayload.remove('content');
    } else {
      screenPayload['content'] = content;
    }
    return <String, dynamic>{
      'scope': scope,
      'revision': revision,
      'media_count': mediaCount,
      'can_publish': canPublish,
      if (permissions.isNotEmpty) 'permissions': permissions,
      if (featureStatus.isNotEmpty) 'feature_status': featureStatus,
      if (voiceConfig.isNotEmpty) 'voice_config': voiceConfig,
      if (permissions['screen_read'] == true && screen.isNotEmpty)
        'screen': screenPayload,
    };
  }
}

class AppVoiceEvent {
  final String type;
  final Map<String, dynamic> data;

  const AppVoiceEvent(this.type, [this.data = const <String, dynamic>{}]);

  factory AppVoiceEvent.fromJson(Map<String, dynamic> json) {
    return AppVoiceEvent(json['type']?.toString() ?? 'unknown', json);
  }

  String get text => data['text']?.toString() ?? '';
}

class AppVoiceTaskField {
  const AppVoiceTaskField({
    required this.key,
    required this.label,
    required this.type,
    required this.required,
    this.value,
    this.options = const <dynamic>[],
  });

  final String key;
  final String label;
  final String type;
  final bool required;
  final dynamic value;
  final List<dynamic> options;

  factory AppVoiceTaskField.fromJson(Map<String, dynamic> json) =>
      AppVoiceTaskField(
        key: json['key']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        type: json['type']?.toString() ?? 'string',
        required: json['required'] == true,
        value: json['value'],
        options: List<dynamic>.from(json['options'] as List? ?? const []),
      );
}

class AppVoiceTaskInteraction {
  const AppVoiceTaskInteraction({
    required this.kind,
    required this.prompt,
    this.fields = const <AppVoiceTaskField>[],
    this.actions = const <String>[],
  });

  final String kind;
  final String prompt;
  final List<AppVoiceTaskField> fields;
  final List<String> actions;

  bool get available => prompt.isNotEmpty || fields.isNotEmpty;

  factory AppVoiceTaskInteraction.fromJson(Map<String, dynamic> json) =>
      AppVoiceTaskInteraction(
        kind: json['kind']?.toString() ?? 'choice',
        prompt: json['prompt']?.toString() ?? '',
        fields: <AppVoiceTaskField>[
          for (final item in json['fields'] as List? ?? const <dynamic>[])
            if (item is Map)
              AppVoiceTaskField.fromJson(Map<String, dynamic>.from(item)),
        ],
        actions: <String>[
          for (final item in json['options'] as List? ?? const <dynamic>[])
            if (item is Map && item['action'] != null)
              item['action'].toString(),
        ],
      );
}

class AppVoiceTask {
  const AppVoiceTask({
    required this.taskRef,
    required this.batchRef,
    required this.title,
    required this.capabilityId,
    required this.status,
    required this.stage,
    required this.revision,
    required this.cancellable,
    this.retryable = false,
    bool undoable = false,
    this.undoExpiresAt = 0,
    this.interaction,
    this.progressPercent,
    this.resultSummary = '',
    this.errorCode = '',
    this.updatedAt = 0,
    this.draft,
  }) : _undoable = undoable;

  final String taskRef;
  final String batchRef;
  final String title;
  final String capabilityId;
  final String status;
  final String stage;
  final int? progressPercent;
  final int revision;
  final bool cancellable;
  final bool retryable;
  final bool _undoable;
  final double undoExpiresAt;
  final AppVoiceTaskInteraction? interaction;
  final String resultSummary;
  final String errorCode;
  final double updatedAt;
  final AppVoiceDraft? draft;

  static const Set<String> activeStatuses = <String>{
    'queued',
    'running',
    'waiting_device',
    'waiting_confirmation',
    'waiting_input',
    'cancel_requested',
  };

  bool get active => activeStatuses.contains(status);
  bool get waitingConfirmation => status == 'waiting_confirmation';
  bool get failed => status == 'failed';
  bool get undoable =>
      _undoable &&
      (undoExpiresAt <= 0 ||
          DateTime.now().millisecondsSinceEpoch / 1000 <= undoExpiresAt);

  factory AppVoiceTask.fromJson(Map<String, dynamic> json) {
    final rawProgress = (json['progress_percent'] as num?)?.toInt();
    return AppVoiceTask(
      taskRef: json['task_ref']?.toString() ?? '',
      batchRef: json['batch_ref']?.toString() ?? '',
      title: json['title']?.toString() ?? '語音任務',
      capabilityId: json['capability_id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'queued',
      stage: json['stage']?.toString() ?? '',
      progressPercent: rawProgress?.clamp(0, 100).toInt(),
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      cancellable: json['cancellable'] == true,
      retryable: json['retryable'] == true,
      undoable: json['undoable'] == true,
      undoExpiresAt: (json['undo_expires_at'] as num?)?.toDouble() ?? 0,
      interaction: json['interaction'] is Map
          ? AppVoiceTaskInteraction.fromJson(
              Map<String, dynamic>.from(json['interaction'] as Map),
            )
          : null,
      resultSummary: json['result_summary']?.toString() ?? '',
      errorCode: json['error_code']?.toString() ?? '',
      updatedAt: (json['updated_at'] as num?)?.toDouble() ?? 0,
      draft: json['draft'] is Map
          ? AppVoiceDraft.fromJson(
              Map<String, dynamic>.from(json['draft'] as Map),
            )
          : null,
    );
  }
}

class AppVoiceGuideStep {
  const AppVoiceGuideStep({
    required this.title,
    required this.instruction,
    this.destination = '',
  });

  final String title;
  final String instruction;
  final String destination;

  factory AppVoiceGuideStep.fromJson(Map<String, dynamic> json) =>
      AppVoiceGuideStep(
        title: json['title']?.toString() ?? '',
        instruction: json['instruction']?.toString() ?? '',
        destination: json['destination']?.toString() ?? '',
      );
}

class AppVoiceGuide {
  const AppVoiceGuide({
    required this.guideId,
    required this.title,
    required this.summary,
    required this.steps,
    this.currentStep = 0,
  });

  final String guideId;
  final String title;
  final String summary;
  final List<AppVoiceGuideStep> steps;
  final int currentStep;

  AppVoiceGuide get previous => AppVoiceGuide(
    guideId: guideId,
    title: title,
    summary: summary,
    steps: steps,
    currentStep: (currentStep - 1).clamp(0, steps.length - 1).toInt(),
  );

  AppVoiceGuide get next => AppVoiceGuide(
    guideId: guideId,
    title: title,
    summary: summary,
    steps: steps,
    currentStep: (currentStep + 1).clamp(0, steps.length - 1).toInt(),
  );

  factory AppVoiceGuide.fromJson(Map<String, dynamic> json) {
    final steps = <AppVoiceGuideStep>[
      for (final item in json['steps'] as List? ?? const <dynamic>[])
        if (item is Map)
          AppVoiceGuideStep.fromJson(Map<String, dynamic>.from(item)),
    ];
    final rawStep = (json['current_step'] as num?)?.toInt() ?? 0;
    return AppVoiceGuide(
      guideId: json['guide_id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'App 操作指南',
      summary: json['summary']?.toString() ?? '',
      steps: steps,
      currentStep: steps.isEmpty
          ? 0
          : rawStep.clamp(0, steps.length - 1).toInt(),
    );
  }
}

class AppVoicePermissionRepair {
  const AppVoicePermissionRepair({
    required this.title,
    required this.message,
    required this.destination,
    this.permissions = const <String>[],
  });

  final String title;
  final String message;
  final String destination;
  final List<String> permissions;

  factory AppVoicePermissionRepair.fromJson(Map<String, dynamic> json) =>
      AppVoicePermissionRepair(
        title: json['title']?.toString() ?? '需要開啟語音權限',
        message: json['message']?.toString() ?? '',
        destination: json['destination']?.toString() ?? 'voice_settings',
        permissions: <String>[
          for (final item
              in json['missing_permissions'] as List? ?? const <dynamic>[])
            item.toString(),
        ],
      );
}

class AppVoiceAction {
  final String actionId;
  final String intent;
  final Map<String, dynamic> arguments;
  final String scope;
  final int baseRevision;
  final bool confirmed;

  const AppVoiceAction({
    required this.actionId,
    required this.intent,
    this.arguments = const <String, dynamic>{},
    this.scope = 'global',
    this.baseRevision = 0,
    this.confirmed = false,
  });

  factory AppVoiceAction.fromJson(Map<String, dynamic> json) {
    return AppVoiceAction(
      actionId: json['action_id']?.toString() ?? '',
      intent: json['intent']?.toString() ?? '',
      arguments: json['arguments'] is Map
          ? Map<String, dynamic>.from(json['arguments'] as Map)
          : const <String, dynamic>{},
      scope: json['scope']?.toString() ?? 'global',
      baseRevision: (json['base_revision'] as num?)?.toInt() ?? 0,
      confirmed: json['confirmed'] == true,
    );
  }
}

class AppVoiceActionResult {
  final bool success;
  final String message;
  final String status;
  final String? errorCode;
  final Map<String, dynamic> data;

  const AppVoiceActionResult(
    this.success,
    this.message, {
    String? status,
    this.errorCode,
    this.data = const {},
  }) : status = status ?? (success ? 'success' : 'failed');

  const AppVoiceActionResult.success(
    String message, {
    String status = 'success',
    Map<String, dynamic> data = const {},
  }) : this(true, message, status: status, data: data);
  const AppVoiceActionResult.failure(
    String message, {
    String? errorCode,
    Map<String, dynamic> data = const {},
  }) : this(false, message, errorCode: errorCode, data: data);

  Map<String, dynamic> toJson() => {
    'result_version': 1,
    'success': success,
    'status': status,
    'message': message,
    if (errorCode != null) 'error_code': errorCode,
    if (data.isNotEmpty) 'data': data,
  };
}

class AppVoiceAudio {
  final String mimeType;
  final Uint8List bytes;

  const AppVoiceAudio(this.mimeType, this.bytes);

  factory AppVoiceAudio.fromJson(Map<String, dynamic> json) {
    return AppVoiceAudio(
      json['mime_type']?.toString() ?? 'audio/wav',
      base64Decode(json['base64']?.toString() ?? ''),
    );
  }
}
