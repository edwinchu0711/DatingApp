import 'dart:convert';
import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/calendar_creation_notice.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'support/memory_cache_store.dart';
import 'support/fake_google_calendar_gateway.dart';

void main() {
  for (final beforeOpen in [false, true]) {
    testWidgets(
      'new calendar item refreshes scrolls and glows (beforeOpen=$beforeOpen)',
      (tester) async {
        final previousCache = AppCache.instanceForTesting;
        final previousUser = AppSession.instance.user;
        final previousMode = AppSession.instance.mode;
        final previousGoogle =
            GoogleCalendarConnectionController.instanceForTesting;
        final cache = AppCache(store: MemoryCacheStore());
        AppCache.instanceForTesting = cache;
        AppSession.instance.user = {r'$id': 'focus-owner'};
        AppSession.instance.mode = SessionMode.online;
        cache.allow('focus-owner');
        GoogleCalendarConnectionController.instanceForTesting =
            GoogleCalendarConnectionController(
              gateway: FakeGoogleCalendarGateway(),
            );
        final today = DateTime.now();
        Map<String, dynamic> event(String id, int days, String title) => {
          'event_id': id,
          'source_type': 'personal',
          'status': 'confirmed',
          'title': title,
          'start_at': today.add(Duration(days: days)).toIso8601String(),
          'end_at': today.add(Duration(days: days, hours: 1)).toIso8601String(),
          'location': '',
          'notes': '',
          'revision': 1,
        };
        final oldEvents = [
          for (var i = 0; i < 24; i++) event('event-$i', i, '原有行程 $i'),
        ];
        final created = AyueCalendarEvent.fromJson(
          event('created', 28, '剛新增的咖啡行程'),
        );
        var eventReads = 0;
        final api = AyueV3ApiService(
          client: MockClient((request) async {
            if (request.url.path == '/api/calendar/events') {
              eventReads++;
              // Simulate a stale list response racing the successful creation.
              return http.Response(
                jsonEncode({'events': oldEvents}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            return http.Response('{"enabled":true}', 200);
          }),
        );
        addTearDown(() {
          final notice = CalendarCreationNotice.instance.forOwner(
            'focus-owner',
          );
          if (notice != null) CalendarCreationNotice.instance.consume(notice);
          api.dispose();
          AppCache.instanceForTesting = previousCache;
          AppSession.instance.user = previousUser;
          AppSession.instance.mode = previousMode;
          GoogleCalendarConnectionController.instanceForTesting =
              previousGoogle;
        });
        if (beforeOpen) {
          CalendarCreationNotice.instance.publish('focus-owner', created);
        }
        await tester.pumpWidget(
          MaterialApp(
            home: AyueCalendarPage(userId: 'focus-owner', api: api),
          ),
        );
        await tester.pump();
        if (!beforeOpen) {
          await tester.pumpAndSettle();
          final baselineReads = eventReads;
          CalendarCreationNotice.instance.publish('focus-owner', created);
          await tester.pump();
          expect(eventReads, greaterThan(baselineReads));
        }
        Finder glow() => find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer &&
              widget.decoration is BoxDecoration &&
              ((widget.decoration as BoxDecoration).boxShadow?.isNotEmpty ??
                  false),
        );
        for (var frame = 0; frame < 120 && glow().evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(glow(), findsOneWidget);
        expect(find.text('剛新增的咖啡行程').hitTestable(), findsOneWidget);
        final list = tester.widget<ListView>(find.byType(ListView).first);
        expect(list.controller!.offset, greaterThan(0));
        expect(CalendarCreationNotice.instance.forOwner('focus-owner'), isNull);
        await tester.pump(const Duration(seconds: 3));
        expect(glow(), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
