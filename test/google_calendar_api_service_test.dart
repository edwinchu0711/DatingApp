import 'dart:convert';

import 'package:dating_app/services/google_calendar_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: const <String, String>{
    'content-type': 'application/json; charset=utf-8',
  },
);

void main() {
  test('uses an Appwrite bearer JWT and parses connection status', () async {
    late http.Request captured;
    final service = GoogleCalendarApiService(
      client: MockClient((request) async {
        captured = request;
        return _json(<String, dynamic>{
          'state': 'connected',
          'connected': true,
          'connected_at': '2026-09-13T03:00:00Z',
          'last_synced_at': null,
        });
      }),
      jwtProvider: () async => 'appwrite-jwt',
    );

    final status = await service.getStatus();

    expect(status.connected, isTrue);
    expect(captured.method, 'GET');
    expect(
      captured.url.toString(),
      'https://service.misproject.us.ci/api/integrations/google-calendar/status',
    );
    expect(captured.headers['Authorization'], 'Bearer appwrite-jwt');
  });

  test('accepts only the expected Google authorization origin', () async {
    final service = GoogleCalendarApiService(
      client: MockClient(
        (_) async => _json(<String, dynamic>{
          'authorization_url':
              'https://accounts.google.com/o/oauth2/v2/auth?state=opaque',
        }),
      ),
      jwtProvider: () async => 'jwt',
    );

    final uri = await service.beginAuthorization();

    expect(uri.host, 'accounts.google.com');
    expect(uri.queryParameters['state'], 'opaque');
  });

  test('projects only Google-tagged read-only events', () async {
    late http.Request captured;
    final service = GoogleCalendarApiService(
      client: MockClient((request) async {
        captured = request;
        return _json(<String, dynamic>{
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'event_id': 'google_one',
              'source_type': 'google',
              'status': 'confirmed',
              'title': 'Google 晚餐',
              'start_at': '2026-09-14T11:00:00Z',
              'end_at': '2026-09-14T12:00:00Z',
              'timezone': 'Asia/Taipei',
              'location': '台北 101',
              'notes': '',
              'participants': <String>[],
              'revision': 0,
            },
            <String, dynamic>{
              'event_id': 'unexpected',
              'source_type': 'personal',
              'title': '不應進入 Google 結果',
            },
          ],
          'fetched_at': '2026-09-13T04:00:00Z',
          'truncated': false,
        });
      }),
      jwtProvider: () async => 'jwt',
    );

    final page = await service.getEvents(
      from: DateTime(2026, 9, 13),
      to: DateTime(2026, 12, 12),
    );

    expect(page.events.map((event) => event.eventId), <String>['google_one']);
    expect(page.events.single.location, '台北 101');
    expect(captured.url.queryParameters, <String, String>{
      'from': '2026-09-13',
      'to': '2026-12-12',
    });
  });

  test('decodes structured backend errors', () async {
    final service = GoogleCalendarApiService(
      client: MockClient(
        (_) async => _json(<String, dynamic>{
          'detail': <String, dynamic>{
            'code': 'google_calendar_reauth_required',
          },
        }, 409),
      ),
      jwtProvider: () async => 'jwt',
    );

    await expectLater(
      service.getEvents(from: DateTime(2026, 9, 13), to: DateTime(2026, 9, 14)),
      throwsA(
        isA<GoogleCalendarApiException>()
            .having((error) => error.statusCode, 'statusCode', 409)
            .having(
              (error) => error.code,
              'code',
              'google_calendar_reauth_required',
            ),
      ),
    );
  });
}
