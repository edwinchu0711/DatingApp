import 'dart:convert';
import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_ayue_result.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/app_voice/app_voice_interaction.dart';
import 'package:dating_app/services/app_voice/app_voice_navigation_observer.dart';
import 'package:dating_app/pages/main_page.dart';
import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth implements AuthService {
  @override
  Future<models.User?> getCurrentUser() async => models.User.fromMap({
    r'$id': 'owner',
    'name': 'Owner',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  });
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('$invocation');
}

class _CalendarScope implements AppVoicePageScope {
  @override
  AppVoicePageContext get voiceContext =>
      const AppVoicePageContext(scope: 'calendar');
  @override
  Future<AppVoiceActionResult> executeVoiceAction(
    AppVoiceAction action,
  ) async => throw StateError('Direct API expected');
}

class _NavigationInteraction extends AppVoiceInteractionController {
  _NavigationInteraction({required super.preferences});
  final taps = <String>[];
  @override
  bool get animationsEnabled => true;
  @override
  Future<bool> waitForAnchor(
    String id, {
    Duration timeout = const Duration(milliseconds: 900),
  }) async => true;
  @override
  Future<void> animateTap({
    Iterable<String> anchorIds = const [],
    Offset? fallback,
  }) async {
    taps.addAll(anchorIds);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'saving a calendar event animates back, chat tab and calendar entry in order',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AppVoicePreferences();
      await prefs.load();
      await prefs.setPermission('calendar_write', true);
      await prefs.setPermission('places', false);
      final interaction = _NavigationInteraction(preferences: prefs);
      final nav = GlobalKey<NavigatorState>();
      final main = MainPageController.instance;
      void selected() {
        final index = main.takeRequestedIndex();
        if (index != null) main.completeSelection(index);
      }

      main.addListener(selected);
      addTearDown(() {
        main.removeListener(selected);
        interaction.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [AppVoiceNavigationObserver.instance],
          home: const Scaffold(body: Text('main')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('recommendations')),
        ),
      );
      await tester.pumpAndSettle();
      final api = AyueV3ApiService(
        client: MockClient(
          (_) async => http.Response(
            '{"event":{"event_id":"new","title":"meeting","source_type":"personal"}}',
            200,
          ),
        ),
      );
      addTearDown(api.dispose);
      final executor = AppVoiceActionExecutor(
        nav,
        auth: _Auth(),
        ayueV3: api,
        preferences: prefs,
        interaction: interaction,
      );
      AppVoiceActionResult? completed;
      final pending = executor
          .execute(
            const AppVoiceAction(
              actionId: 'calendar',
              intent: 'calendar.create',
              arguments: {
                'title': 'meeting',
                'date': '2026-09-21',
                'start_time': '10:00',
                'end_time': '11:00',
              },
              confirmed: true,
              scope: 'global',
              baseRevision: 0,
            ),
          )
          .then((result) {
            completed = result;
            return result;
          });
      for (var frame = 0; frame < 100 && completed == null; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(completed, isNotNull);
      expect((await pending).success, isTrue);
      expect(
        interaction.taps,
        containsAllInOrder([
          'voice.navigation.back',
          'voice.nav.chat',
          'voice.chat.calendar',
        ]),
      );
      expect(find.byType(AyueCalendarPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'voice receives place cards even when the text summary leaves them out',
    () {
      final result = ayueVoiceResult(
        AyueV3FinalResponse.fromJson({
          'reply': '台東可以去海邊走走。',
          'place_cards': [
            {'name': '台東山海咖啡', 'category': 'cafe', 'address_summary': '台東市'},
          ],
        }),
      );
      expect(result.data['recommendations'].single['name'], '台東山海咖啡');
      expect(result.toJson()['result_version'], 1);
    },
  );

  for (final scenario in [
    'found',
    'full-name',
    'missing',
    'ambiguous',
    'unavailable',
  ]) {
    test('calendar address lookup: $scenario', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = AppVoicePreferences();
      await preferences.load();
      await preferences.setPermission('calendar_write', true);
      await preferences.setPermission('places', true);
      final scope = _CalendarScope();
      AppVoiceScopeRegistry.instance.register(scope);
      addTearDown(() => AppVoiceScopeRegistry.instance.unregister(scope));
      final requests = <http.Request>[];
      Map<String, dynamic>? saved;
      final api = AyueV3ApiService(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/autocomplete')) {
            if (scenario == 'unavailable') return http.Response('{}', 503);
            return http.Response(
              jsonEncode({
                'suggestions': [
                  if (scenario != 'missing')
                    {
                      'name': scenario == 'full-name'
                          ? '台東山海咖啡 Mountain Cafe'
                          : '台東山海咖啡',
                      'place_id': 'cafe',
                    },
                  if (scenario == 'ambiguous')
                    {'name': '台東山海咖啡', 'place_id': 'another-branch'},
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.url.path.endsWith('/details')) {
            return http.Response(
              jsonEncode({
                'place': {'name': '台東山海咖啡', 'address': '台東市山海路1號'},
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          expect(request.url.path, '/api/calendar/events');
          saved = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'event': {
                'event_id': 'new',
                'source_type': 'personal',
                'title': saved!['title'],
                'status': 'confirmed',
                'start_at': '2026-09-21T10:00:00+08:00',
                'end_at': '2026-09-21T11:00:00+08:00',
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        auth: _Auth(),
        ayueV3: api,
        preferences: preferences,
      );
      final result = await executor.execute(
        AppVoiceAction(
          actionId: 'create',
          intent: 'calendar.create',
          arguments: const {
            'title': '台東山海咖啡',
            'date': '2026-09-21',
            'start_time': '10:00',
            'end_time': '11:00',
          },
          confirmed: true,
          scope: 'global',
          baseRevision: 0,
        ),
      );
      expect(result.success, isTrue, reason: result.message);
      expect(saved!['title'], '台東山海咖啡');
      expect(
        saved!['location'],
        ['found', 'full-name'].contains(scenario) ? '台東市山海路1號' : '',
      );
      expect(
        requests.where((r) => r.url.path.contains('direct_chat')),
        isEmpty,
      );
      if (['found', 'full-name'].contains(scenario)) {
        expect(
          jsonDecode(requests[0].body)['session_token'],
          jsonDecode(requests[1].body)['session_token'],
        );
      } else {
        expect(requests.where((r) => r.url.path.endsWith('/details')), isEmpty);
      }
    });
  }
}
