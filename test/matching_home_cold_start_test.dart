import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dating_app/pages/matching_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/main_tab_snapshot_cache.dart';
import 'package:dating_app/services/matching_home_cache.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';

http.Response json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> snapshot({bool invitation = false}) => {
  'analysis': {
    'my_context': '上次近況',
    'optimization_items': [
      {'trait': '書店', 'reason': '喜歡安靜的地方'},
    ],
  },
  'invitations': [
    if (invitation)
      {
        'match_id': 'cached-invite',
        'from_user': 'friend',
        'from_user_name': '小晴',
        'reason': '同樣喜歡閱讀',
        'receiver_reason': '上次收到的邀請',
      },
  ],
  'invitation_names': {'friend': '小晴'},
  'pending_dates': [],
  'pending_dates_loaded': true,
  'hub_pending': 2,
  'hub_supported': true,
};

Future<void> seedColdHome({bool invitation = false}) async {
  final store = MemoryCacheStore();
  final cache = AppCache(store: store);
  AppCache.instanceForTesting = cache;
  await MatchingHomeCache(cache: cache).save(
    'owner',
    snapshot(invitation: invitation),
    sessionEpoch: AppSession.instance.epoch,
    ticket: cache.generation('owner'),
  );
  // Simulate process recreation: neither the AppCache map nor the tab cache
  // contains the previous successful render anymore.
  AppCache.instanceForTesting = AppCache(store: store);
  MainTabSnapshotCache.instance.clear();
}

Future<void> frames(WidgetTester tester, [int count = 18]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Widget page() => MaterialApp(
  theme: AppTheme.getThemeData(ThemeType.etherealDrift),
  home: const MediaQuery(
    data: MediaQueryData(disableAnimations: true),
    child: MatchingPage(),
  ),
);

http.Response fallback(http.Request request) => json({
  'rooms': [],
  'notifications': [],
  'items': [],
  'hub_room_id': 'ai_room::owner::match_hub',
  'pending_action_count': 0,
  'search': {'status': 'idle'},
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  prepareCacheBridgeFixture();
  late Directory temporary;
  setUpAll(() {
    temporary = Directory.systemTemp.createTempSync('matching-home-tests-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => temporary.path,
        );
  });
  tearDownAll(() => temporary.deleteSync(recursive: true));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.epoch++;
    AppSession.instance.user = {
      r'$id': 'owner',
      'name': 'Owner',
      'status': true,
      'emailVerification': false,
      'phoneVerification': false,
      'mfa': false,
      'prefs': <String, dynamic>{},
      'targets': <dynamic>[],
    };
    AppSession.instance.mode = SessionMode.online;
    MainTabSnapshotCache.instance.clear();
  });
  tearDown(() {
    AppSession.instance.epoch++;
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
    AppCache.instanceForTesting = null;
  });

  testWidgets(
    'cold startup renders persisted matching content before any live read completes',
    (tester) async {
      await seedColdHome();
      final network = Completer<void>();
      await http.runWithClient(
        () async {
          await tester.pumpWidget(page());
          await frames(tester);
          await tester.scrollUntilVisible(
            find.text('書店：喜歡安靜的地方'),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text('書店：喜歡安靜的地方'), findsOneWidget);
          expect(network.isCompleted, isFalse);
          network.complete();
          await frames(tester);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 300));
        },
        () => MockClient((request) async {
          await network.future;
          return fallback(request);
        }),
      );
    },
  );

  testWidgets('a slow analysis does not delay a live pending-date section', (
    tester,
  ) async {
    AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
    final analysis = Completer<http.Response>();
    var dateReads = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(page());
        await frames(tester);
        expect(analysis.isCompleted, isFalse);
        expect(dateReads, greaterThan(0));
        await tester.scrollUntilVisible(
          find.text('先顯示的約會'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('先顯示的約會'), findsOneWidget);
        analysis.complete(json({}));
        await frames(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
      () => MockClient((request) async {
        if (request.url.path == '/api/init') return analysis.future;
        if (request.url.path == '/api/relationship/date/pending') {
          dateReads++;
          return json({
            'items': [
              {
                'coordination_id': 'date-1',
                'other_id': 'friend',
                'other_name': '小晴',
                'status': 'active',
                'revision': 1,
                'form': {'activity': '先顯示的約會'},
                'confirmations': {},
              },
            ],
          });
        }
        return fallback(request);
      }),
    );
  });

  testWidgets(
    'a disk-only invitation cannot submit a decision before live verification',
    (tester) async {
      await seedColdHome(invitation: true);
      final notifications = Completer<http.Response>();
      var decisions = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(page());
          await frames(tester);
          await tester.scrollUntilVisible(
            find.text('小晴'),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('小晴'));
          await frames(tester);
          await tester.ensureVisible(find.text('接受邀請'));
          await tester.tap(find.text('接受邀請'));
          await frames(tester);
          expect(decisions, 0);
          notifications.complete(json({'notifications': []}));
          await frames(tester);
          expect(decisions, 0);
          expect(find.text('目前無法確認這張邀請的最新狀態，請更新後再試。'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 300));
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/notifications') {
            return notifications.future;
          }
          if (request.method == 'POST' &&
              request.url.path.contains('decision')) {
            decisions++;
          }
          return fallback(request);
        }),
      );
    },
  );
}
