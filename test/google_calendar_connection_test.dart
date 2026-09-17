import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/google_calendar_api_service.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:dating_app/widgets/google_calendar_connection_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_google_calendar_gateway.dart';

void main() {
  late Map<String, dynamic>? previousUser;
  late SessionMode previousMode;

  setUp(() {
    previousUser = AppSession.instance.user;
    previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
  });

  tearDown(() {
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
  });

  test('loads events only after a connected status', () async {
    final event = AyueCalendarEvent.fromJson(<String, dynamic>{
      'event_id': 'google_one',
      'source_type': 'google',
      'status': 'confirmed',
      'title': 'Google 行程',
      'start_at': '2026-09-14T11:00:00Z',
      'end_at': '2026-09-14T12:00:00Z',
      'revision': 0,
    });
    final gateway = FakeGoogleCalendarGateway(
      status: const GoogleCalendarConnectionStatus(
        state: GoogleCalendarConnectionState.connected,
        connected: true,
      ),
      events: <AyueCalendarEvent>[event],
      fetchedAt: DateTime.utc(2026, 9, 13, 4),
    );
    final controller = GoogleCalendarConnectionController(gateway: gateway);

    await controller.ensureLoaded('owner');
    final events = await controller.fetchEvents(
      'owner',
      from: DateTime(2026, 9, 13),
      to: DateTime(2026, 9, 14),
    );

    expect(events.single.eventId, 'google_one');
    expect(gateway.statusCalls, 1);
    expect(gateway.eventCalls, 1);
    expect(controller.status.lastSyncedAt, DateTime.utc(2026, 9, 13, 4));
  });

  testWidgets('connection card states the permission is read-only', (
    tester,
  ) async {
    final gateway = FakeGoogleCalendarGateway(
      status: const GoogleCalendarConnectionStatus(
        state: GoogleCalendarConnectionState.connected,
        connected: true,
      ),
    );
    final controller = GoogleCalendarConnectionController(gateway: gateway);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GoogleCalendarConnectionCard(
            userId: 'owner',
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Google 日曆已連接'), findsOneWidget);
    expect(find.text('只讀取主要日曆；APP 無法新增、修改或刪除 Google 行程。'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '檢查狀態'), findsOneWidget);
  });

  testWidgets('connection action launches only the server-issued Google URL', (
    tester,
  ) async {
    final gateway = FakeGoogleCalendarGateway(
      status: const GoogleCalendarConnectionStatus.disconnected(),
      authorizationUri: Uri.parse(
        'https://accounts.google.com/o/oauth2/v2/auth?state=opaque',
      ),
    );
    final controller = GoogleCalendarConnectionController(gateway: gateway);
    Uri? launched;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GoogleCalendarConnectionCard(
            userId: 'owner',
            controller: controller,
            authorizationLauncher: (uri) async {
              launched = uri;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '連接'));
    await tester.pumpAndSettle();

    expect(launched?.host, 'accounts.google.com');
    expect(gateway.authorizationCalls, 1);
    expect(find.widgetWithText(OutlinedButton, '檢查連線'), findsOneWidget);
  });
}
