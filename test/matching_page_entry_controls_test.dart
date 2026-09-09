import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/match_hub_page.dart';
import 'package:dating_app/pages/matching_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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
        await tester.pumpWidget(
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
        await tester.pumpWidget(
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
}
