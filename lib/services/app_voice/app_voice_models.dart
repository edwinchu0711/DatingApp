import 'dart:convert';
import 'dart:typed_data';
import 'app_voice_capabilities.dart';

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
    return <String, dynamic>{
      'scope': scope,
      'revision': revision,
      'media_count': mediaCount,
      'can_publish': canPublish,
      if (permissions.isNotEmpty) 'permissions': permissions,
      if (featureStatus.isNotEmpty) 'feature_status': featureStatus,
      if (voiceConfig.isNotEmpty) 'voice_config': voiceConfig,
      if (permissions['screen_read'] == true && screen.isNotEmpty)
        'screen': {
          ...screen,
          'items': items,
          'selected_ref': items.any((e) => e['ref'] == screen['selected_ref'])
              ? screen['selected_ref']
              : '',
          'available_actions': [
            for (final name in screen['available_actions'] as List? ?? const [])
              if (_allowsAction(name)) name,
          ],
        },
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
