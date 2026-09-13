import 'dart:convert';

import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'requests only the current contact and reads the minimal unread row',
    () async {
      final service = MatchmakingApiService(
        client: MockClient((request) async {
          expect(request.url.path, '/api/contacts');
          expect(request.url.queryParameters, {
            'user_id': 'owner',
            'unread_for': 'peer',
          });
          return http.Response(
            jsonEncode({
              'contacts': [
                {'id': 'peer', 'mediator_unread_count': 7},
              ],
            }),
            200,
          );
        }),
      );
      expect(await service.getMediatorUnreadCount('owner', 'peer'), 7);
      service.dispose();
    },
  );

  test(
    'accepts a legacy full list and selects only the matching contact',
    () async {
      final service = MatchmakingApiService(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'contacts': [
                {
                  'id': 'unrelated',
                  'name': 'Other',
                  'mediator_unread_count': 99,
                },
                {
                  'id': 'peer',
                  'name': 'Peer',
                  'role': 'user',
                  'mediator_unread_count': '3',
                },
              ],
            }),
            200,
          ),
        ),
      );
      expect(await service.getMediatorUnreadCount('owner', 'peer'), 3);
      service.dispose();
    },
  );

  test('blocked or missing contact reports zero unread', () async {
    final service = MatchmakingApiService(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'contacts': []}), 200),
      ),
    );
    expect(await service.getMediatorUnreadCount('owner', 'blocked'), 0);
    service.dispose();
  });

  test(
    'invalid response and server errors propagate for polling backoff',
    () async {
      var requests = 0;
      final service = MatchmakingApiService(
        client: MockClient((_) async {
          if (requests++ == 0) return http.Response('{"contacts":{}}', 200);
          return http.Response('{"detail":"temporarily unavailable"}', 503);
        }),
      );
      await expectLater(
        service.getMediatorUnreadCount('owner', 'peer'),
        throwsA(isA<MatchmakingApiException>()),
      );
      await expectLater(
        service.getMediatorUnreadCount('owner', 'peer'),
        throwsA(isA<MatchmakingApiException>()),
      );
      service.dispose();
    },
  );
}
