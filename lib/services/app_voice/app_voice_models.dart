import 'dart:convert';
import 'dart:typed_data';

enum AppVoicePhase { idle, connecting, listening, processing, speaking, failed }

class AppVoicePageContext {
  final String scope;
  final int revision;
  final int mediaCount;
  final bool canPublish;
  final Map<String, bool> permissions;
  final Map<String, dynamic> featureStatus;
  final Map<String, dynamic> voiceConfig;

  const AppVoicePageContext({
    this.scope = 'global',
    this.revision = 0,
    this.mediaCount = 0,
    this.canPublish = false,
    this.permissions = const <String, bool>{},
    this.featureStatus = const <String, dynamic>{},
    this.voiceConfig = const <String, dynamic>{},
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
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'scope': scope,
    'revision': revision,
    'media_count': mediaCount,
    'can_publish': canPublish,
    if (permissions.isNotEmpty) 'permissions': permissions,
    if (featureStatus.isNotEmpty) 'feature_status': featureStatus,
    if (voiceConfig.isNotEmpty) 'voice_config': voiceConfig,
  };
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

  const AppVoiceActionResult(this.success, this.message);

  const AppVoiceActionResult.success(String message) : this(true, message);
  const AppVoiceActionResult.failure(String message) : this(false, message);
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
