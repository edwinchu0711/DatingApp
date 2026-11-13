import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/ayue_whisper_script_history.dart';
import 'package:dating_app/services/app_voice/ayue_whisper_script_preferences.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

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
  const roomKey = 'owner|other';

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AyueWhisperScriptPreferences.instance = AyueWhisperScriptPreferences();
    AyueWhisperScriptHistory.instance = AyueWhisperScriptHistory();
  });

  testWidgets('offline script history is merged into the private chat', (
    tester,
  ) async {
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = _testUser('owner');
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    await AyueWhisperScriptHistory.instance.append(
      const AyueWhisperScriptHistoryRecord(
        id: 'offline-1',
        userText: '本機使用者訊息',
        ayueText: '本機阿月台詞',
        lineIndex: 0,
        timestamp: 100,
      ),
      roomKeyValue: roomKey,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MediatorPrivateChatPage(
          currentUserId: 'owner',
          otherUserId: 'other',
          otherUserName: '小明',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本機使用者訊息'), findsOneWidget);
    expect(find.text('本機阿月台詞'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
  });

  testWidgets('sending with an enabled script advances the local line', (
    tester,
  ) async {
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = _testUser('owner');
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    final preferences = AyueWhisperScriptPreferences.instance;
    await preferences.setLines(roomKey, const <String>['第一句', '第二句']);
    await preferences.setEnabled(roomKey, true);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediatorPrivateChatPage(
          currentUserId: 'owner',
          otherUserId: 'other',
          otherUserName: '小明',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(preferences.stateFor(roomKey).hasScript, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      isNot(false),
    );
    await tester.enterText(find.byType(TextField).first, '嗨');
    await tester.pump();
    expect(find.text('嗨'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    expect(find.text('嗨'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();

    expect(find.text('第一句'), findsOneWidget);
    expect(preferences.stateFor(roomKey).progress, 1);
    final records = AyueWhisperScriptHistory.instance.recordsFor(roomKey);
    expect(records, hasLength(1));
    expect(records.single.userText, '嗨');
    expect(records.single.ayueText, '第一句');

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
  });

  testWidgets('holding the title for three seconds opens the script page', (
    tester,
  ) async {
    final previousCache = AppCache.instanceForTesting;
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    AppSession.instance.user = _testUser('owner');
    AppSession.instance.mode = SessionMode.offline;
    addTearDown(() {
      PushNotificationService.instance.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );
      AppCache.instanceForTesting = previousCache;
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: MediatorPrivateChatPage(
          currentUserId: 'owner',
          otherUserId: 'other',
          otherUserName: '小明',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('阿月悄悄話')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 3));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('悄悄話腳本'), findsOneWidget);
    expect(find.textContaining('與 小明 的悄悄話'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    PushNotificationService.instance.didChangeAppLifecycleState(
      AppLifecycleState.paused,
    );
    await tester.pump();
  });
}
