import 'dart:async';
import 'dart:convert';
import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/voice_operational_status.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/app_voice/app_voice_surface.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const actions = ['calendar.update', 'calendar.cancel', 'ui.target.select'];

class _CurrentTargetScope implements AppVoiceTargetScope {
  _CurrentTargetScope(this.name, {required this.active});

  final String name;
  bool active;

  @override
  bool get isCurrent => active;

  @override
  AppVoicePageContext get voiceContext => AppVoicePageContext(scope: name);

  @override
  Future<AppVoiceActionResult> executeVoiceAction(
    AppVoiceAction action,
  ) async => const AppVoiceActionResult.success('ok');

  @override
  AppVoiceTarget? resolveTarget(String ref) => null;
}

class _NoProfileAuth implements AuthService {
  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => throw StateError('profile unavailable');
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth access');
}

List<AppVoiceTarget> targets({int revision = 1}) => [
  for (final id in ['event-a', 'event-b'])
    AppVoiceTarget(
      key: id,
      localId: id,
      revision: revision,
      kind: 'calendar_event',
      label: '晚餐',
      actions: actions,
      attributes: const {'date': '2026-09-13'},
    ),
];

Widget surface({
  int revision = 1,
  bool ready = true,
  List<AppVoiceTarget>? items,
  GlobalKey<NavigatorState>? navigatorKey,
}) => MaterialApp(
  navigatorKey: navigatorKey,
  home: AppVoiceSurface(
    ownerId: 'owner',
    scope: 'calendar',
    ready: ready,
    actions: actions,
    targets: items ?? targets(revision: revision),
    child: Scaffold(
      body: Column(
        children: [
          for (final id in ['event-a', 'event-b'])
            AppVoiceTargetMarker(targetKey: id, child: Text(id)),
        ],
      ),
    ),
  ),
);

AppVoiceAction action(String intent, String ref, {int? revision}) {
  final context = AppVoiceScopeRegistry.instance.context;
  return AppVoiceAction(
    actionId: '$intent-$ref',
    intent: intent,
    scope: context.scope,
    baseRevision: revision ?? context.revision,
    confirmed: true,
    arguments: {'target_ref': ref, 'target': '晚餐'},
  );
}

class _ContextVoiceStatus extends VoiceStatusApi {
  @override
  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async => {
    'success': true,
    'data': {
      'cooldown': {
        'state': 'clear',
        'server_time': DateTime.now().toUtc().toIso8601String(),
        'until': null,
      },
    },
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.user = {r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
  });
  tearDown(() {
    AppSession.instance.user = null;
  });

  test('scope registry skips inactive offstage tabs', () {
    final visible = _CurrentTargetScope('visible', active: true);
    final offstage = _CurrentTargetScope('offstage', active: false);
    AppVoiceScopeRegistry.instance.register(visible);
    AppVoiceScopeRegistry.instance.register(offstage);
    addTearDown(() {
      AppVoiceScopeRegistry.instance.unregister(offstage);
      AppVoiceScopeRegistry.instance.unregister(visible);
    });

    expect(AppVoiceScopeRegistry.instance.context.scope, 'visible');
    offstage.active = true;
    AppVoiceScopeRegistry.instance.navigationChanged();
    expect(AppVoiceScopeRegistry.instance.context.scope, 'offstage');
  });

  test('structured results retain success/message and expose typed errors', () {
    expect(const AppVoiceActionResult.success('完成').toJson()['success'], true);
    final result = const AppVoiceActionResult.failure(
      '已更新',
      errorCode: 'stale_target',
    ).toJson();
    expect(result['status'], 'failed');
    expect(result['error_code'], 'stale_target');
  });

  testWidgets('screen refs omit local IDs and obey data permissions', (
    tester,
  ) async {
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    final context = AppVoiceScopeRegistry.instance.context;
    Map<String, dynamic> wire(Map<String, bool> permissions) => context
        .withRuntime(
          permissions: permissions,
          featureStatus: {},
          voiceConfig: {},
        )
        .toJson();
    final granted = wire({'screen_read': true, 'calendar_read': true});
    expect((granted['screen'] as Map)['items'], hasLength(2));
    expect(jsonEncode(granted), isNot(contains('event-a')));
    expect(jsonEncode(granted), isNot(contains('localId')));
    expect(wire({'screen_read': true})['screen']['items'], isEmpty);
    expect(wire({}).containsKey('screen'), false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice selection and touch share the same selected item', (
    tester,
  ) async {
    await tester.pumpWidget(surface());
    await tester.pumpAndSettle();
    final context = AppVoiceScopeRegistry.instance.context;
    final refs = (context.screen['items'] as List)
        .map((e) => e['ref'] as String)
        .toList();
    final preferences = AppVoicePreferences();
    await preferences.load();
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      preferences: preferences,
    );
    final result = await executor.execute(action('ui.target.select', refs[1]));
    await tester.pumpAndSettle();
    expect(result.success, true);
    expect(result.data['selected']['ref'], refs[1]);
    expect(
      AppVoiceScopeRegistry.instance.context.screen['selected_ref'],
      refs[1],
    );
    await tester.tap(find.text('event-a'));
    await tester.pumpAndSettle();
    expect(
      AppVoiceScopeRegistry.instance.context.screen['selected_ref'],
      refs[0],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'identical polling preserves refs and data changes invalidate them',
    (tester) async {
      await tester.pumpWidget(surface());
      await tester.pumpAndSettle();
      final scope =
          AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
      final before = scope.voiceContext;
      final ref = before.screen['items'][0]['ref'] as String;
      await tester.pumpWidget(surface());
      await tester.pumpAndSettle();
      expect(scope.voiceContext.revision, before.revision);
      expect(scope.resolveTarget(ref), isNotNull);
      await tester.pumpWidget(surface(revision: 2));
      await tester.pumpAndSettle();
      expect(scope.resolveTarget(ref), isNull);
      final executor = AppVoiceActionExecutor(
        GlobalKey<NavigatorState>(),
        preferences: AppVoicePreferences(),
      );
      expect(
        (await executor.execute(
          action('calendar.cancel', ref, revision: before.revision),
        )).success,
        false,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'covered routes, offline surfaces, and switched accounts cannot resolve',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(surface(navigatorKey: nav));
      await tester.pumpAndSettle();
      final scope =
          AppVoiceScopeRegistry.instance.current as AppVoiceTargetScope;
      final ref = scope.voiceContext.screen['items'][0]['ref'] as String;
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('other')),
        ),
      );
      await tester.pumpAndSettle();
      expect(scope.resolveTarget(ref), isNull);
      expect(AppVoiceScopeRegistry.instance.context.scope, 'global');
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(scope.resolveTarget(ref), isNotNull);
      AppSession.instance.user = {r'$id': 'another'};
      expect(scope.resolveTarget(ref), isNull);
      AppSession.instance.user = {r'$id': 'owner'};
      await tester.pumpWidget(surface(navigatorKey: nav, ready: false));
      await tester.pumpAndSettle();
      expect(scope.resolveTarget(ref), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('screen snapshots are capped and mark omitted items', (
    tester,
  ) async {
    await tester.pumpWidget(
      surface(
        items: [
          for (var i = 0; i < 30; i++)
            AppVoiceTarget(
              key: '$i',
              kind: 'calendar_event',
              localId: 'private-$i',
              label: '行程$i',
            ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      AppVoiceScopeRegistry.instance.context.screen['items'],
      hasLength(20),
    );
    expect(AppVoiceScopeRegistry.instance.context.screen['truncated'], true);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same-name contacts send only to the locally bound recipient', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppVoiceSurface(
          ownerId: 'owner',
          scope: 'chat',
          actions: const ['chat.request_send'],
          targets: [
            for (final id in ['friend-a', 'friend-b'])
              AppVoiceTarget(
                key: id,
                localId: id,
                label: '小安',
                kind: 'contact',
                actions: const ['chat.request_send'],
              ),
          ],
          child: const Scaffold(body: Text('chat')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = AppVoiceScopeRegistry.instance.context;
    final ref = context.screen['items'][1]['ref'];
    final sent = <Map<String, dynamic>>[];
    final contacts = MatchmakingApiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'contacts': [
              for (final id in ['friend-a', 'friend-b'])
                {'id': id, 'name': '小安'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    final chat = ChatService(
      statusApi: _ContextVoiceStatus(),
      client: MockClient((request) async {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{"detail":"test delivery failure"}', 500);
      }),
    );
    final prefs = AppVoicePreferences();
    await prefs.load();
    await prefs.setPermission('chat_send', true);
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      auth: _NoProfileAuth(),
      matchmaking: contacts,
      chat: chat,
      preferences: prefs,
    );
    final result = await executor.execute(
      AppVoiceAction(
        actionId: 'send-second',
        intent: 'chat.request_send',
        scope: context.scope,
        baseRevision: context.revision,
        confirmed: true,
        arguments: {'target_ref': ref, 'contact_name': '小安', 'message': '我可以'},
      ),
    );
    expect(sent, hasLength(1));
    expect(sent.single['contact_id'], 'friend-b');
    expect(result.success, false);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('targeted hub timeout returns a structured failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppVoiceSurface(
          ownerId: 'owner',
          scope: 'match_hub',
          actions: const ['ayue.public_query'],
          targets: const [
            AppVoiceTarget(
              key: 'match',
              localId: 'match',
              kind: 'match_invitation',
              label: '小安',
              revision: 1,
              actions: ['ayue.public_query'],
            ),
          ],
          child: const Scaffold(body: Text('hub')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = AppVoiceScopeRegistry.instance.context;
    final prefs = AppVoicePreferences();
    await prefs.load();
    await prefs.setPermission('match_actions', true);
    final api = AyueV3ApiService(
      client: MockClient((_) async => throw TimeoutException('slow')),
    );
    final executor = AppVoiceActionExecutor(
      GlobalKey<NavigatorState>(),
      ayueV3: api,
      preferences: prefs,
    );
    final result = await executor.execute(
      AppVoiceAction(
        actionId: 'timeout',
        intent: 'ayue.public_query',
        confirmed: true,
        scope: context.scope,
        baseRevision: context.revision,
        arguments: {
          'domain': 'matching',
          'question': '接受這張',
          'target_ref': context.screen['items'][0]['ref'],
        },
      ),
    );
    expect(result.success, false);
    expect(result.errorCode, 'network_error');
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });

  for (final changed in [false, true]) {
    testWidgets(
      'calendar target uses exact local identity; changed revision=$changed',
      (tester) async {
        await tester.pumpWidget(surface());
        await tester.pumpAndSettle();
        final ref =
            AppVoiceScopeRegistry.instance.context.screen['items'][1]['ref']
                as String;
        final writes = <String>[];
        final api = AyueV3ApiService(
          client: MockClient((request) async {
            if (request.method == 'GET') {
              return http.Response(
                jsonEncode({
                  'events': [
                    for (final id in ['event-a', 'event-b'])
                      {
                        'event_id': id,
                        'source_type': 'personal',
                        'title': '晚餐',
                        'status': 'confirmed',
                        'revision': changed ? 2 : 1,
                        'start_at': '2026-09-13T18:00:00+08:00',
                        'end_at': '2026-09-13T19:00:00+08:00',
                      },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            writes.add(request.url.path);
            // A canonical conflict also tests that structured errors reach the model.
            return http.Response('{"detail":"revision_conflict"}', 409);
          }),
        );
        final prefs = AppVoicePreferences();
        await prefs.load();
        await prefs.setPermission('calendar_write', true);
        final executor = AppVoiceActionExecutor(
          GlobalKey<NavigatorState>(),
          ayueV3: api,
          preferences: prefs,
        );
        final result = await executor.execute(action('calendar.cancel', ref));
        expect(result.success, false);
        expect(result.errorCode, 'stale_target');
        expect(
          writes,
          changed ? isEmpty : ['/api/calendar/events/event-b/cancel'],
        );
        api.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
