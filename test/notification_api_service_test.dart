import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dating_app/services/notification_api_service.dart';

void main() {
  test('notification preferences default on and preserve scoped mutes', () {
    final preferences = NotificationPreferences.fromJson(<String, dynamic>{
      'muted_peer_ids': <String>['peer-1'],
      'muted_mediator_ids': <String>['peer-2'],
    });

    expect(preferences.globalEnabled, isTrue);
    expect(
      preferences.enabledFor(NotificationSurface.pair, targetId: 'peer-1'),
      isFalse,
    );
    expect(
      preferences.enabledFor(
        NotificationSurface.mediatorPrivate,
        targetId: 'peer-2',
      ),
      isFalse,
    );
    expect(preferences.enabledFor(NotificationSurface.publicAyue), isTrue);
  });

  test('global switch overrides but does not erase scoped settings', () {
    final preferences = NotificationPreferences.fromJson(<String, dynamic>{
      'global_enabled': false,
      'public_ayue_enabled': true,
      'muted_peer_ids': <String>['peer-1'],
    });

    expect(preferences.enabledFor(NotificationSurface.publicAyue), isFalse);
    expect(preferences.mutedPeerIds, contains('peer-1'));
  });

  test('API uses fixed service host and typed preference payload', () async {
    late Uri seenUri;
    late Map<String, dynamic> seenBody;
    final client = MockClient((request) async {
      seenUri = request.url;
      seenBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'global_enabled': true,
          'public_ayue_enabled': true,
          'muted_peer_ids': <String>[],
          'muted_mediator_ids': <String>['other'],
        }),
        200,
      );
    });
    final service = NotificationApiService(client: client);

    final result = await service.updatePreference(
      userId: 'owner',
      scope: 'mediator_private',
      targetId: 'other',
      enabled: false,
    );

    expect(seenUri.origin, 'https://service.misproject.us.ci');
    expect(seenUri.path, '/api/push/preferences');
    expect(seenBody, <String, dynamic>{
      'user_id': 'owner',
      'scope': 'mediator_private',
      'enabled': false,
      'target_id': 'other',
    });
    expect(result.mutedMediatorIds, contains('other'));
    service.dispose();
  });

  test(
    'presence identifies exact visible surface and browser session',
    () async {
      late Map<String, dynamic> seenBody;
      final service = NotificationApiService(
        client: MockClient((request) async {
          seenBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('{"status":"ok"}', 200);
        }),
      );

      await service.reportPresence(
        userId: 'owner',
        sessionId: 'browser-1',
        visible: true,
        surface: NotificationSurface.mediatorPrivate,
        conversationId: 'mediator_private::owner::other',
        otherUserId: 'other',
      );

      expect(seenBody['session_id'], 'browser-1');
      expect(seenBody['surface'], 'mediator_private');
      expect(seenBody['conversation_id'], 'mediator_private::owner::other');
      expect(seenBody['other_user_id'], 'other');
      service.dispose();
    },
  );
}
