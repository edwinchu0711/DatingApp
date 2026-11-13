import 'dart:convert';

import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/pair_script/pair_script_history.dart';
import 'package:dating_app/services/pair_script/pair_script_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonResponse(Map<String, dynamic> body, [int status = 200]) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  const roomKey = 'owner|dandan_senior';

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PairScriptPreferences.instance = PairScriptPreferences();
    PairScriptHistory.instance = PairScriptHistory();
  });

  test(
    'preferences normalize limits, progress, and blocking duration',
    () async {
      final preferences = PairScriptPreferences.instance;
      final steps = <PairScriptStep>[
        const PairScriptStep(replyText: '第一步'),
        const PairScriptStep(
          replyText: '第二步',
          warningLevel: PairScriptWarningLevel.restricted,
          blockSeconds: 0,
        ),
        const PairScriptStep(replyText: '   '),
      ];

      await preferences.setSteps(roomKey, steps);
      var state = preferences.stateFor(roomKey);
      expect(state.steps, hasLength(2));
      expect(state.enabled, isFalse);
      expect(state.nextStep?.replyText, '第一步');
      expect(state.steps[1].effectiveBlockSeconds, 60);

      await preferences.setEnabled(roomKey, true);
      await preferences.advanceProgress(roomKey);
      state = preferences.stateFor(roomKey);
      expect(state.progress, 1);
      expect(state.hasScript, isTrue);
      expect(state.isFinished, isFalse);

      await preferences.advanceProgress(roomKey);
      state = preferences.stateFor(roomKey);
      expect(state.isFinished, isTrue);
      expect(state.nextStep, isNull);

      await preferences.resetProgress(roomKey);
      expect(preferences.stateFor(roomKey).progress, 0);

      final blockedUntil = DateTime.now().add(const Duration(seconds: 90));
      await preferences.setBlockedUntil(roomKey, blockedUntil);
      state = preferences.stateFor(roomKey);
      expect(state.isBlocked, isTrue);
      expect(state.remainingBlockSeconds, greaterThanOrEqualTo(89));

      await preferences.clearBlockedUntil(roomKey);
      expect(preferences.stateFor(roomKey).blockedUntil, isNull);
    },
  );

  test('blocked and restricted steps may omit the reply', () async {
    final preferences = PairScriptPreferences.instance;
    await preferences.setSteps(roomKey, const <PairScriptStep>[
      PairScriptStep(
        replyText: '',
        warningLevel: PairScriptWarningLevel.blocked,
      ),
      PairScriptStep(
        replyText: '',
        warningLevel: PairScriptWarningLevel.restricted,
      ),
      PairScriptStep(
        replyText: '',
        warningLevel: PairScriptWarningLevel.warning,
      ),
    ]);

    final state = preferences.stateFor(roomKey);
    expect(state.steps, hasLength(2));
    expect(state.steps.every((step) => !step.hasReply), isTrue);
    expect(state.steps[0].effectiveBlockSeconds, 60);

    final reloaded = PairScriptPreferences();
    await reloaded.load();
    expect(reloaded.stateFor(roomKey).steps, hasLength(2));
    expect(
      reloaded.stateFor(roomKey).steps[1].warningLevel,
      PairScriptWarningLevel.restricted,
    );
  });

  test('preferences cap steps and keep rooms isolated', () async {
    final preferences = PairScriptPreferences.instance;
    await preferences.setSteps(roomKey, <PairScriptStep>[
      for (var index = 0; index < PairScriptPreferences.maxSteps + 3; index++)
        PairScriptStep(replyText: 'reply-$index'),
    ]);
    await preferences.setEnabled(roomKey, true);
    await preferences.advanceProgress(roomKey);

    expect(
      preferences.stateFor(roomKey).steps,
      hasLength(PairScriptPreferences.maxSteps),
    );
    expect(preferences.stateFor(roomKey).progress, 1);
    expect(preferences.stateFor('owner|someone_else').steps, isEmpty);
  });

  test(
    'history keeps only the newest records per room and the newest rooms',
    () async {
      final history = PairScriptHistory.instance;
      for (var index = 0; index < 105; index++) {
        await history.append(
          PairScriptHistoryRecord(
            id: 'record-$index',
            userText: 'user-$index',
            replyText: 'reply-$index',
            stepIndex: index,
            timestamp: 1000 + index.toDouble(),
          ),
          roomKeyValue: roomKey,
        );
      }
      final records = history.recordsFor(roomKey);
      expect(records, hasLength(PairScriptHistory.maxRecordsPerRoom));
      expect(records.first.id, 'record-5');
      expect(records.last.id, 'record-104');
      expect(records.last.replyText, 'reply-104');

      for (var index = 0; index < PairScriptHistory.maxRooms + 1; index++) {
        await history.append(
          PairScriptHistoryRecord(
            id: 'room-$index',
            userText: 'user',
            replyText: 'reply',
            stepIndex: 0,
            timestamp: index.toDouble(),
          ),
          roomKeyValue: 'owner|other-$index',
        );
      }
      expect(history.recordsFor('owner|other-0'), isEmpty);
      expect(history.recordsFor('owner|other-20'), hasLength(1));

      await history.clear(roomKeyValue: roomKey);
      expect(history.recordsFor(roomKey), isEmpty);
    },
  );

  test(
    'chat service clearMessages sends DELETE and returns the deleted count',
    () async {
      late http.Request captured;
      final service = ChatService(
        client: MockClient((request) async {
          captured = request;
          return _jsonResponse({'status': 'success', 'deleted': 7});
        }),
      );
      addTearDown(service.dispose);

      final deleted = await service.clearMessages(
        currentUserId: 'owner',
        contactId: 'dandan_senior',
      );

      expect(deleted, 7);
      expect(captured.method, 'DELETE');
      expect(captured.url.path, '/api/messages/dandan_senior');
      expect(captured.url.queryParameters['user_id'], 'owner');
    },
  );
}
