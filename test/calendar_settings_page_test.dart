import 'dart:convert';

import 'package:dating_app/pages/calendar_settings_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_google_calendar_gateway.dart';

void main() {
  testWidgets('calendar settings owns Ayue permission and Google connection', (
    tester,
  ) async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    final previousController =
        GoogleCalendarConnectionController.instanceForTesting;
    final previousRevision = AppSession.instance.calendarRevision.value;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    GoogleCalendarConnectionController.instanceForTesting =
        GoogleCalendarConnectionController(
          gateway: FakeGoogleCalendarGateway(),
        );
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
      AppSession.instance.calendarRevision.value = previousRevision;
      GoogleCalendarConnectionController.instanceForTesting =
          previousController;
    });

    final requests = <http.Request>[];
    final api = AyueV3ApiService(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{'mediator_calendar_access': true}),
            200,
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{'mediator_calendar_access': false}),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CalendarSettingsPage(userId: 'owner', api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('行事曆設定'), findsOneWidget);
    expect(find.text('允許阿月讀取行事曆'), findsOneWidget);
    expect(find.text('Google 日曆尚未開放'), findsOneWidget);
    final switchFinder = find.descendant(
      of: find.byKey(const Key('calendar_settings_ayue_access')),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(switchFinder).value, isTrue);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    final update = requests.singleWhere((request) => request.method == 'PATCH');
    expect(update.url.path, '/api/calendar/settings');
    expect(jsonDecode(update.body), <String, dynamic>{
      'user_id': 'owner',
      'mediator_calendar_access': false,
    });
    expect(AppSession.instance.calendarRevision.value, previousRevision + 1);

    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });
}
