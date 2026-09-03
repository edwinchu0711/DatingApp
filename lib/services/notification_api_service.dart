import 'app_session.dart';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'chat_service.dart';

enum NotificationSurface { none, pair, mediatorPrivate, publicAyue }

extension NotificationSurfaceWire on NotificationSurface {
  String get wireName => switch (this) {
    NotificationSurface.none => 'none',
    NotificationSurface.pair => 'pair',
    NotificationSurface.mediatorPrivate => 'mediator_private',
    NotificationSurface.publicAyue => 'public_ayue',
  };
}

class NotificationPreferences {
  final bool globalEnabled;
  final bool publicAyueEnabled;
  final Set<String> mutedPeerIds;
  final Set<String> mutedMediatorIds;

  const NotificationPreferences({
    this.globalEnabled = true,
    this.publicAyueEnabled = true,
    this.mutedPeerIds = const <String>{},
    this.mutedMediatorIds = const <String>{},
  });

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    Set<String> stringSet(Object? value) => value is List
        ? value
              .map((item) => item.toString())
              .where((item) => item.isNotEmpty)
              .toSet()
        : <String>{};
    return NotificationPreferences(
      globalEnabled: json['global_enabled'] != false,
      publicAyueEnabled: json['public_ayue_enabled'] != false,
      mutedPeerIds: stringSet(json['muted_peer_ids']),
      mutedMediatorIds: stringSet(json['muted_mediator_ids']),
    );
  }

  bool enabledFor(NotificationSurface surface, {String targetId = ''}) {
    if (!globalEnabled) return false;
    return switch (surface) {
      NotificationSurface.publicAyue => publicAyueEnabled,
      NotificationSurface.mediatorPrivate => !mutedMediatorIds.contains(
        targetId,
      ),
      NotificationSurface.pair => !mutedPeerIds.contains(targetId),
      NotificationSurface.none => globalEnabled,
    };
  }
}

class NotificationApiService {
  NotificationApiService({http.Client? client})
    : _client = client ?? SessionHttpClient();

  final http.Client _client;

  String get _baseUrl {
    if (ChatService.configuredBaseUrl.isNotEmpty) {
      return ChatService.configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
    }
    return 'https://service.misproject.us.ci';
  }

  Future<NotificationPreferences> getPreferences(String userId) async {
    final response = await _client
        .get(
          Uri.parse(
            '$_baseUrl/api/push/preferences',
          ).replace(queryParameters: <String, String>{'user_id': userId}),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Failed to load notification preferences (${response.statusCode})',
      );
    }
    return NotificationPreferences.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Future<NotificationPreferences> updatePreference({
    required String userId,
    required String scope,
    required bool enabled,
    String? targetId,
  }) async {
    final response = await _client
        .patch(
          Uri.parse('$_baseUrl/api/push/preferences'),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, dynamic>{
            'user_id': userId,
            'scope': scope,
            'enabled': enabled,
            if (targetId != null && targetId.isNotEmpty) 'target_id': targetId,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Failed to update notification preferences (${response.statusCode})',
      );
    }
    return NotificationPreferences.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Future<void> reportPresence({
    required String userId,
    required String sessionId,
    required bool visible,
    required NotificationSurface surface,
    String conversationId = '',
    String otherUserId = '',
  }) async {
    final response = await _client
        .put(
          Uri.parse('$_baseUrl/api/push/presence'),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, dynamic>{
            'user_id': userId,
            'session_id': sessionId,
            'visible': visible,
            'surface': surface.wireName,
            'conversation_id': conversationId,
            'other_user_id': otherUserId,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Failed to report notification presence (${response.statusCode})',
      );
    }
  }

  Future<void> markRead({
    required String userId,
    required NotificationSurface surface,
    required String conversationId,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/push/read'),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, dynamic>{
            'user_id': userId,
            'surface': surface.wireName,
            'conversation_id': conversationId,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Failed to mark notification read (${response.statusCode})',
      );
    }
  }

  void dispose() => _client.close();
}
