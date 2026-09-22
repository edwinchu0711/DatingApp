import 'dart:async';
import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/pages/matching_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/memory_cache_store.dart';

http.Response _response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> _pumpCachedWidget(WidgetTester tester, Widget widget) async {
  // Create the asynchronous cache in the widget test's fake clock, and keep
  // the new cold-start snapshot reads away from the host filesystem.
  AppCache.instanceForTesting ??= AppCache(store: MemoryCacheStore());
  await tester.pumpWidget(widget);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = null;
    AppSession.instance.epoch++;
  });
  tearDown(() => AppCache.instanceForTesting = null);

  testWidgets('drift entry keeps only the matching hub bar', (tester) async {
    final session = AppSession.instance;
    final previousUser = session.user;
    final previousMode = session.mode;
    session.user = models.User.fromMap({
      r'$id': 'owner',
      'name': '測試使用者',
      'status': true,
      'emailVerification': false,
      'phoneVerification': false,
      'mfa': false,
      'prefs': <String, dynamic>{},
      'targets': <dynamic>[],
    }).toMap();
    session.mode = SessionMode.online;
    addTearDown(() {
      session.user = previousUser;
      session.mode = previousMode;
    });

    await http.runWithClient(
      () async {
        await _pumpCachedWidget(
          tester,
          MaterialApp(
            theme: AppTheme.getThemeData(ThemeType.etherealDrift),
            home: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: MatchingPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('和阿月聊聊'), findsNothing);
        expect(find.text('阿月牽線'), findsOneWidget);
        final hubAvatar = tester.widget<GlowAvatar>(find.byType(GlowAvatar));
        expect(hubAvatar.fallbackIcon, Icons.auto_awesome);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.label == '和阿月聊聊',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
      () => MockClient(
        (request) async => _response({
          'hub_room_id': matchHubRoomId('owner'),
          'hub_cards': [],
          'pending_action_count': 0,
          'rooms': [],
          'notifications': [],
          'dates': [],
        }),
      ),
    );
  });

  testWidgets(
    'match hub entry stays available during a stale unsupported read',
    (tester) async {
      final session = AppSession.instance;
      final previousUser = session.user;
      final previousMode = session.mode;
      session.user = models.User.fromMap({
        r'$id': 'owner',
        'name': '測試使用者',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      }).toMap();
      session.mode = SessionMode.online;
      expect(session.userId, 'owner');
      addTearDown(() {
        session.user = previousUser;
        session.mode = previousMode;
      });

      await http.runWithClient(
        () async {
          await _pumpCachedWidget(
            tester,
            MaterialApp(
              theme: AppTheme.getThemeData(ThemeType.etherealDrift),
              home: const MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: MatchingPage(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('阿月牽線'), findsOneWidget);
          expect(find.textContaining('重新連線'), findsOneWidget);

          final hubCard = find.ancestor(
            of: find.text('阿月牽線'),
            matching: find.byType(GlassCard),
          );
          expect(hubCard, findsOneWidget);
          final cardWidget = tester.widget<GlassCard>(hubCard);
          expect(cardWidget.onTap, isNotNull);
          cardWidget.onTap!();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(MatchHubPage), findsOneWidget);
          expect(find.text('目前服務尚未提供邀請專區，請稍後再試。'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient(
          (request) async => _response({
            'feature_flags': {'match_hub_v1': false},
            'hub_room_id': '',
            'hub_cards': [],
            'pending_action_count': 0,
            'rooms': [],
            'notifications': [],
            'dates': [],
            'messages': [],
          }),
        ),
      );
    },
  );

  testWidgets('radar keeps a full-size stable tap target', (tester) async {
    final session = AppSession.instance;
    final previousUser = session.user;
    final previousMode = session.mode;
    session.user = models.User.fromMap({
      r'$id': 'owner',
      'name': '測試使用者',
      'status': true,
      'emailVerification': false,
      'phoneVerification': false,
      'mfa': false,
      'prefs': <String, dynamic>{},
      'targets': <dynamic>[],
    }).toMap();
    session.mode = SessionMode.online;
    addTearDown(() {
      session.user = previousUser;
      session.mode = previousMode;
    });

    await http.runWithClient(
      () async {
        await _pumpCachedWidget(
          tester,
          MaterialApp(
            theme: AppTheme.getThemeData(ThemeType.etherealDrift),
            home: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: MatchingPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final gesture = find.byKey(const ValueKey('matching_radar_gesture'));
        final detector = tester.widget<GestureDetector>(gesture);
        expect(tester.getSize(gesture), const Size(268, 288));
        expect(detector.onTap, isNotNull);
        expect(detector.onTapUp, isNull);
        expect(detector.onLongPressStart, isNotNull);
        expect(tester.takeException(), isNull);
      },
      () => MockClient(
        (request) async => _response({
          'hub_room_id': matchHubRoomId('owner'),
          'hub_cards': [],
          'pending_action_count': 0,
          'rooms': [],
          'notifications': [],
          'dates': [],
          'messages': [],
        }),
      ),
    );
  });

  testWidgets(
    'radar ignores scrolling and every accepted tap opens Ayue chat',
    (tester) async {
      final session = AppSession.instance;
      final previousUser = session.user;
      final previousMode = session.mode;
      session.user = models.User.fromMap({
        r'$id': 'owner',
        'name': '測試使用者',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      }).toMap();
      session.mode = SessionMode.online;
      addTearDown(() {
        session.user = previousUser;
        session.mode = previousMode;
      });
      var blockRefresh = false;
      final refreshStarted = Completer<void>();
      final refreshGate = Completer<http.Response>();

      await http.runWithClient(
        () async {
          await _pumpCachedWidget(
            tester,
            MaterialApp(
              theme: AppTheme.getThemeData(ThemeType.etherealDrift),
              home: const MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: MatchingPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final radar = find.byKey(const ValueKey('matching_radar_gesture'));
          final scrollGesture = await tester.startGesture(
            tester.getCenter(radar),
          );
          await scrollGesture.moveBy(const Offset(0, -40));
          await tester.pump();
          await scrollGesture.up();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.byType(MatchingPage), findsOneWidget);
          expect(find.byType(MatchChatPage), findsNothing);

          final gesture = await tester.startGesture(tester.getCenter(radar));
          await gesture.moveBy(const Offset(0, 22));
          await tester.pump();
          await gesture.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.byType(MatchChatPage), findsOneWidget);

          blockRefresh = true;
          Navigator.of(tester.element(find.byType(MatchChatPage))).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byType(MatchingPage), findsOneWidget);
          expect(refreshStarted.isCompleted, isTrue);

          await tester.tap(radar);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.byType(MatchChatPage), findsOneWidget);
          expect(tester.takeException(), isNull);
          refreshGate.complete(
            _response({
              'hub_room_id': matchHubRoomId('owner'),
              'hub_cards': [],
              'pending_action_count': 0,
              'rooms': [],
              'notifications': [],
              'dates': [],
              'messages': [],
            }),
          );
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            PushNotificationService.instance.activeContext,
            isNull,
            reason: 'disposed chat routes must not reactivate after late work',
          );
          // Presence is app-scoped and intentionally remains alive when the
          // active chat is cleared. End the simulated app lifecycle as well.
          PushNotificationService.instance.didChangeAppLifecycleState(
            AppLifecycleState.paused,
          );
          await tester.pump();
        },
        () => MockClient((request) async {
          if (blockRefresh && request.url.path == '/api/init') {
            if (!refreshStarted.isCompleted) refreshStarted.complete();
            return refreshGate.future;
          }
          return _response({
            'hub_room_id': matchHubRoomId('owner'),
            'hub_cards': [],
            'pending_action_count': 0,
            'rooms': [],
            'notifications': [],
            'dates': [],
            'messages': [],
          });
        }),
      );
    },
  );
}
