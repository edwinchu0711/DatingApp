import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/pair_script_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/pair_script/pair_script_history.dart';
import 'package:dating_app/services/pair_script/pair_script_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

const String _roomKey = 'owner|dandan_senior';

Map<String, dynamic> _testUser(String id) {
  return models.User.fromMap(<String, dynamic>{
    r'$id': id,
    'name': '測試使用者',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  }).toMap();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PairScriptPreferences.instance = PairScriptPreferences();
    PairScriptHistory.instance = PairScriptHistory();
  });

  testWidgets('saving a blocked step with an empty reply preserves it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PairScriptPage(
          currentUserId: 'owner',
          otherUserId: 'dandan_senior',
          otherUserName: '單單學長',
          roomId: 'room-1',
          clearServerHistory: () async => 0,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addButton = find.textContaining('新增一步');
    await tester.scrollUntilVisible(
      addButton,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('無').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('訊息攔截（blocked）'));
    await tester.pumpAndSettle();

    expect(find.text('對方的回覆（可留空，代表沒有回覆）'), findsOneWidget);

    final saveButton = find.widgetWithText(FilledButton, '儲存');
    await tester.scrollUntilVisible(
      saveButton,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    final state = PairScriptPreferences.instance.stateFor(_roomKey);
    expect(state.steps, hasLength(1));
    expect(state.steps.single.warningLevel, PairScriptWarningLevel.blocked);
    expect(state.steps.single.replyText, isEmpty);
  });

  testWidgets(
    'clearing history removes local records, progress, block, and cache',
    (tester) async {
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final cache = AppCache(store: MemoryCacheStore());
      AppCache.instanceForTesting = cache;
      AppSession.instance.user = _testUser('owner');
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });

      final preferences = PairScriptPreferences.instance;
      await preferences.setSteps(_roomKey, const <PairScriptStep>[
        PairScriptStep(replyText: '第一句回覆'),
      ]);
      await preferences.setEnabled(_roomKey, true);
      await preferences.advanceProgress(_roomKey);
      await preferences.setBlockedUntil(
        _roomKey,
        DateTime.now().add(const Duration(minutes: 5)),
      );
      await PairScriptHistory.instance.append(
        const PairScriptHistoryRecord(
          id: 'record-1',
          userText: '嗨',
          replyText: '第一句回覆',
          stepIndex: 0,
          timestamp: 1000,
        ),
        roomKeyValue: _roomKey,
      );
      await cache.save('owner', 'messages', 'pair:room-1', <String, dynamic>{
        'messages': <dynamic>[],
      });

      var clearCalls = 0;
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => PairScriptPage(
                        currentUserId: 'owner',
                        otherUserId: 'dandan_senior',
                        otherUserName: '單單學長',
                        roomId: 'room-1',
                        clearServerHistory: () async {
                          clearCalls += 1;
                          return 2;
                        },
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final clearButton = find.widgetWithText(OutlinedButton, '清除配對聊天紀錄');
      await tester.scrollUntilVisible(
        clearButton,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(clearCalls, 0);

      await tester.tap(find.widgetWithText(FilledButton, '清除'));
      await tester.pumpAndSettle();

      expect(clearCalls, 1);
      expect(result, isTrue);
      expect(PairScriptHistory.instance.recordsFor(_roomKey), isEmpty);
      expect(preferences.stateFor(_roomKey).progress, 0);
      expect(preferences.stateFor(_roomKey).blockedUntil, isNull);
      expect(cache.peek('owner', 'messages', 'pair:room-1'), isNull);
    },
  );
}
