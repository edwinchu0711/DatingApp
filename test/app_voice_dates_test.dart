import 'dart:convert';
import 'package:dating_app/services/app_voice/app_voice_dates.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Map<String, dynamic> state;
  late List<http.Request> writes;
  late AppVoiceDates dates;
  late AyueV3ApiService api;
  late DateTime clock;
  setUp(() {
    clock = DateTime(2026, 9, 12);
    writes = [];
    state = {
      'coordination_id': 'server-date-1',
      'status': 'active',
      'revision': 3,
      'invitee_id': 'me',
      'confirmations': <String, dynamic>{},
      'form': <String, dynamic>{
        'date': '2026-09-20',
        'start_time': '18:00',
        'end_time': '20:00',
        'activity': '吃飯',
        'location': '台北',
        'notes': '',
      },
    };
    api = AyueV3ApiService(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          writes.add(request);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['user_id'], 'me');
          expect(body['other_id'], 'friend');
          expect(body['coordination_id'], 'server-date-1');
          if (request.url.path.endsWith('/update')) {
            expect(body['revision'], 3);
            state = {
              ...state,
              'revision': 4,
              'form': body['form'],
              'confirmations': <String, dynamic>{},
            };
          } else if (request.url.path.endsWith('/confirm')) {
            state = {
              ...state,
              'confirmations': {'me': true},
            };
          } else if (request.url.path.endsWith('/respond')) {
            state = {
              ...state,
              'status': body['accepted'] == true ? 'active' : 'declined',
            };
          }
        }
        final result = request.url.path.endsWith('/pending')
            ? {
                'items': [
                  {...state, 'other_id': 'friend', 'other_name': '小安'},
                ],
              }
            : {'coordination': state};
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    dates = AppVoiceDates(api, now: () => clock);
  });
  tearDown(() => api.dispose());

  test('reads actual invitations and accepts only the invitee side', () async {
    state['status'] = 'pending_partner';
    final list = await dates.list('me');
    expect(list.message, contains('1 則約會邀請'));
    final result = await dates.mutate('me', 'friend', 'date.respond', {
      'accepted': true,
    });
    expect(result.success, isTrue);
    expect(result.message, contains('協調中'));
    expect(result.message, isNot(contains('約會已成立')));
    expect(writes.single.url.path, '/api/relationship/date/invite/respond');
  });

  test('voice edits shared form while preserving untouched fields', () async {
    await dates.read('me', 'friend', '小安');
    final result = await dates.mutate('me', 'friend', 'date.update', {
      'changes': {
        'start_time': '19:00',
        'end_time': '21:00',
        'activity': '看電影',
      },
    });
    expect(result.success, isTrue, reason: result.message);
    final form = jsonDecode(writes.single.body)['form'];
    expect(form['location'], '台北');
    expect(form['date'], '2026-09-20');
    expect(form['activity'], '看電影');
    expect(result.message, contains('雙方重新確認'));
  });

  test(
    'changed revision invalidates spoken confirmation without writing',
    () async {
      await dates.read('me', 'friend', '小安');
      state['revision'] = 4;
      final result = await dates.mutate('me', 'friend', 'date.confirm', {});
      expect(result.success, isFalse);
      expect(result.message, contains('舊確認失效'));
      expect(writes, isEmpty);
    },
  );

  test('snapshot expiry and other-account use cannot mutate', () async {
    await dates.read('me', 'friend', '小安');
    clock = clock.add(const Duration(minutes: 3));
    expect(
      (await dates.mutate('me', 'friend', 'date.confirm', {})).success,
      isFalse,
    );
    await dates.read('me', 'friend', '小安');
    expect(
      (await dates.mutate('other', 'friend', 'date.confirm', {})).success,
      isFalse,
    );
    expect(writes, isEmpty);
  });

  test(
    'confirmation reports waiting for partner and never confirms partner',
    () async {
      await dates.read('me', 'friend', '小安');
      final result = await dates.mutate('me', 'friend', 'date.confirm', {});
      expect(result.success, isTrue);
      expect(result.message, contains('等待對方'));
      expect(state['confirmations'], {'me': true});
    },
  );
}
