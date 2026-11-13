import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/voice_message_attempts.dart';
import 'package:dating_app/services/voice_operational_status.dart';
import 'package:dating_app/services/app_voice/app_voice_client.dart';
import 'package:dating_app/services/app_voice/app_voice_action_executor.dart';
import 'package:dating_app/services/app_voice/app_voice_coordinator.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_preferences.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/app_voice/app_voice_speech.dart';
import 'package:dating_app/services/app_voice/app_voice_status_speech.dart';
import 'package:dating_app/widgets/app_voice_assistant_overlay.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> cooldown([int seconds = 0]) => {
  'state': seconds == 0 ? 'clear' : 'active',
  'server_time': '2026-09-21T07:00:00Z',
  'until': seconds == 0
      ? null
      : DateTime.utc(
          2026,
          9,
          21,
          7,
        ).add(Duration(seconds: seconds)).toIso8601String(),
  'remaining_seconds': seconds,
};
AgentQuotaSnapshot quota(
  double percent, {
  bool unlimited = false,
  bool exhausted = false,
  String day = '21',
}) => AgentQuotaSnapshot({
  'state': 'available',
  'remaining_percent': percent,
  'unlimited': unlimited,
  'exhausted': exhausted,
  'server_time': '2026-09-${day}T00:00:00Z',
});

class FakeStatus extends VoiceStatusApi {
  AgentQuotaSnapshot balance = AgentQuotaSnapshot({
    'state': 'available',
    'remaining_percent': 50,
    'unlimited': false,
    'exhausted': false,
    'server_time': '2026-09-21T00:00:00Z',
  });
  Future<Map<String, dynamic>> Function(String attempt)? reader;
  @override
  Future<AgentQuotaSnapshot> quota(String owner) async => balance;
  @override
  Future<Map<String, dynamic>> chat(
    String contactId, {
    String attemptId = '',
  }) async => reader == null
      ? {
          'success': true,
          'data': {'cooldown': cooldown()},
        }
      : reader!(attemptId);
}

class StatusClient implements AppVoiceClient, AppVoiceStatusCapability {
  final controller = StreamController<AppVoiceEvent>.broadcast();
  int connections = 0;
  @override
  bool get supportsOperationalStatus => true;
  @override
  bool get connected => false;
  @override
  Stream<AppVoiceEvent> get events => controller.stream;
  @override
  String get consentVersion => 'test-status';
  @override
  Future<void> prepare() async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> dispose() async {
    await controller.close();
  }

  @override
  Future<void> connect({
    required String userId,
    required AppVoicePageContext context,
    required String inputMode,
    required String outputMode,
    List<String>? scriptLines,
    bool resumeVoice = false,
    List<Map<String, String>>? recentTurns,
  }) async {
    connections++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SilentSpeech implements AppVoiceSpeechDriver {
  @override
  bool get listening => false;
  @override
  Future<void> stopAll() async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class OfflineSpeech extends AppVoiceStatusSpeech {
  @override
  Future<void> stop() async {}
  @override
  Future<bool> speak(String text, String locale) async => false;
  @override
  Future<String?> listen(String locale) async => null;
}

class CooldownExecutor extends AppVoiceActionExecutor {
  CooldownExecutor() : super(GlobalKey<NavigatorState>());
  @override
  Future<AppVoiceActionResult> readOperationalChatStatus({
    String contactName = '',
    AppVoiceTarget? boundTarget,
  }) async => AppVoiceActionResult.failure(
    '冷卻中',
    errorCode: 'risk_cooldown',
    data: {'cooldown': cooldown(1), 'local_contact_id': 'friend'},
  );
}

class DeferredSendScope implements AppVoicePageScope {
  final entered = Completer<void>();
  final finished = Completer<AppVoiceActionResult>();
  @override
  AppVoicePageContext get voiceContext => const AppVoicePageContext(
    scope: 'chat',
    featureStatus: {'surface_action_handler': true},
  );
  @override
  Future<AppVoiceActionResult> executeVoiceAction(AppVoiceAction action) {
    entered.complete();
    return finished.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory cookies;
  setUpAll(() async {
    cookies = await Directory.systemTemp.createTemp('voice-status-tests-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cookies.path,
        );
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await cookies.delete(recursive: true);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'leaving a chat during send does not manufacture a send failure',
    () async {
      final scope = DeferredSendScope();
      final prefs = AppVoicePreferences();
      await prefs.load();
      await prefs.setPermission('chat_send', true);
      AppVoiceScopeRegistry.instance.register(scope);
      try {
        final executor = AppVoiceActionExecutor(
          GlobalKey<NavigatorState>(),
          preferences: prefs,
        );
        final result = executor.execute(
          const AppVoiceAction(
            actionId: 'send',
            intent: 'chat.request_send',
            scope: 'chat',
            confirmed: true,
            arguments: {'contact_name': '小安', 'message': '你好'},
          ),
        );
        await scope.entered.future;
        AppVoiceScopeRegistry.instance.unregister(scope);
        await Future<void>.delayed(Duration.zero);
        scope.finished.complete(const AppVoiceActionResult.success('訊息已送出。'));
        expect((await result).success, isTrue);
      } finally {
        AppVoiceScopeRegistry.instance.unregister(scope);
      }
    },
  );

  test(
    'account change during preflight does not send or retain old drafts',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var sends = 0;
      final api = FakeStatus()
        ..reader = (_) async {
          entered.complete();
          await release.future;
          return {
            'data': {'cooldown': cooldown()},
          };
        };
      final chat = ChatService(
        statusApi: api,
        client: MockClient((_) async {
          sends++;
          return http.Response('{}', 200);
        }),
      );
      final running = chat.sendVoiceMessage(
        senderId: 'old-owner',
        receiverId: 'friend',
        content: '舊草稿',
      );
      await entered.future;
      AppSession.instance.epoch++;
      await VoiceMessageAttempts.instance.clearOwner('old-owner');
      release.complete();
      expect((await running).outcome.errorCode, 'unauthenticated');
      expect(sends, 0);
      expect(
        await VoiceMessageAttempts.instance.last('old-owner', 'friend'),
        isEmpty,
      );
    },
  );

  test(
    'low warning is once per owner device Taiwan day, not at 10% or unlimited',
    () async {
      final warnings = VoiceQuotaWarningStore();
      expect(await warnings.claim('owner', quota(10)), isFalse);
      expect(await warnings.claim('owner', quota(9, unlimited: true)), isFalse);
      expect(await warnings.claim('owner', quota(0, exhausted: true)), isFalse);
      expect(await warnings.claim('owner', quota(9)), isTrue);
      expect(await VoiceQuotaWarningStore().claim('owner', quota(8)), isFalse);
      expect(await warnings.claim('other', quota(8)), isTrue);
      expect(await warnings.claim('owner', quota(9, day: '22')), isTrue);
      expect(quota(.1).exhausted, isFalse);
      expect(quota(.1).message, contains('不到 1%'));
    },
  );

  test('cooldown uses server timestamps instead of device wall clock', () {
    final current = VoiceCooldown(cooldown(135));
    expect(current.remainingSeconds, inInclusiveRange(134, 135));
    expect(current.summary, contains('15:02'));
    expect(VoiceCooldown({'state': 'active'}).known, isFalse);
    expect(VoiceCooldown({'state': 'unknown'}).summary, contains('無法確認'));
  });

  test(
    'quota API coalesces concurrent reads and sends JWT to fixed server',
    () async {
      var calls = 0;
      final release = Completer<void>();
      final api = VoiceStatusApi(
        jwtProvider: () async => 'test-jwt',
        client: MockClient((request) async {
          calls++;
          expect(request.url.host, 'service.misproject.us.ci');
          expect(request.headers['Authorization'], 'Bearer test-jwt');
          await release.future;
          return http.Response(
            jsonEncode({
              'data': {'quota': quota(8).data},
            }),
            200,
          );
        }),
      );
      final first = api.quota('owner');
      final second = api.quota('owner');
      await Future<void>.delayed(Duration.zero);
      release.complete();
      expect((await first).percent, 8);
      expect((await second).percent, 8);
      expect(calls, 1);
    },
  );

  for (final unknown in [false, true]) {
    test(
      'active or unknown cooldown never issues a send (unknown=$unknown)',
      () async {
        var sends = 0;
        final api = FakeStatus()
          ..reader = (_) async => {
            'data': {
              'cooldown': unknown ? {'state': 'unknown'} : cooldown(65),
            },
          };
        final chat = ChatService(
          statusApi: api,
          client: MockClient((_) async {
            sends++;
            return http.Response('{}', 200);
          }),
        );
        final result = await chat.sendVoiceMessage(
          senderId: 'owner',
          receiverId: 'friend',
          content: '你好',
        );
        expect(result.outcome.sent, isFalse);
        expect(result.outcome.delivery, 'not_sent');
        expect(sends, 0);
        expect(
          (await VoiceMessageAttempts.instance.last('owner', 'friend'))['text'],
          '你好',
        );
      },
    );
  }

  for (final blocked in [false, true]) {
    test(
      'delivery is independent of risk level and later cooldown (blocked=$blocked)',
      () async {
        var reads = 0;
        final api = FakeStatus()
          ..reader = (_) async => {
            'data': {'cooldown': cooldown(reads++ == 0 ? 0 : 65)},
          };
        final chat = ChatService(
          statusApi: api,
          client: MockClient((request) async {
            expect(
              jsonDecode(request.body)['client_message_id'],
              startsWith('voice-'),
            );
            return http.Response(
              jsonEncode({
                'is_blocked': blocked,
                'risk_assessment': {
                  'level': 'blocked',
                  'delivery': blocked ? 'blocked' : 'delivered',
                  'sanction_exempted': !blocked,
                  'sender_directive': {
                    'action': 'show_modal_warning',
                    'target_user_id': 'owner',
                    'content': {'body': '請先休息'},
                    'cooldown_seconds': 65,
                  },
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final result = await chat.sendVoiceMessage(
          senderId: 'owner',
          receiverId: 'friend',
          content: '你好',
        );
        expect(result.outcome.sent, !blocked);
        expect(result.outcome.cooldown.active, isTrue);
        expect(result.outcome.senderMessage, '請先休息');
        expect(result.outcome.message, contains(blocked ? '沒有送出' : '已送出'));
      },
    );
  }

  for (final delivered in [false, true]) {
    test(
      'timeout reconciles receipt and never automatically resends ($delivered)',
      () async {
        var sends = 0;
        final ids = <String>[];
        final api = FakeStatus()
          ..reader = (id) async {
            if (id.isNotEmpty) ids.add(id);
            return {
              'data': {
                'cooldown': cooldown(),
                if (id.isNotEmpty)
                  'delivery': {'state': delivered ? 'delivered' : 'unknown'},
              },
            };
          };
        final chat = ChatService(
          statusApi: api,
          client: MockClient((_) async {
            sends++;
            throw TimeoutException('synthetic timeout');
          }),
        );
        final first = await chat.sendVoiceMessage(
          senderId: 'owner',
          receiverId: 'friend',
          content: '你好',
        );
        expect(first.outcome.sent, delivered);
        if (!delivered) {
          final again = await chat.sendVoiceMessage(
            senderId: 'owner',
            receiverId: 'friend',
            content: '你好',
          );
          expect(again.outcome.errorCode, 'delivery_unknown');
          expect(ids.toSet().length, 1);
        }
        expect(sends, 1);
      },
    );
  }

  test('quota rejection preserves code and draft', () async {
    final chat = ChatService(
      statusApi: FakeStatus(),
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'detail': {
              'code': 'agent_quota_exhausted',
              'message': 'Agent 額度不足',
            },
          }),
          403,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    final result = await chat.sendVoiceMessage(
      senderId: 'owner',
      receiverId: 'friend',
      content: '你好',
    );
    expect(result.outcome.errorCode, 'agent_quota_exhausted');
    expect(result.outcome.delivery, 'not_sent');
  });

  test(
    'unsent draft remains definitely unsent across a reopened status query',
    () async {
      final store = VoiceMessageAttempts.instance;
      await store.prepare('owner', 'friend', '草稿');
      final result = await store.readStatus('owner', 'friend', FakeStatus());
      expect(
        statusMap(statusMap(result['data'])['delivery'])['state'],
        'not_sent',
      );
      expect(await store.lastContact('owner'), 'friend');
      await store.clearOwner('owner');
      expect(await store.lastContact('owner'), isNull);
      expect(await store.last('owner', 'friend'), isEmpty);
    },
  );

  for (final unavailable in [false, true]) {
    test(
      'cooldown expiry rechecks authority and only announces confirmed clear ($unavailable)',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final previousUser = AppSession.instance.user;
        final previousReady = AppSession.instance.profileReady;
        final previousMode = AppSession.instance.mode;
        AppSession.instance.user = {r'$id': 'cooldown-owner'};
        AppSession.instance.profileReady = true;
        AppSession.instance.mode = SessionMode.online;
        SharedPreferences.setMockInitialValues({
          'app_voice_consent_test-status': true,
        });
        var reads = 0;
        final api = FakeStatus()
          ..balance = quota(0, exhausted: true)
          ..reader = (_) async {
            reads++;
            return {
              'data': {
                'cooldown': unavailable ? {'state': 'unknown'} : cooldown(),
              },
            };
          };
        final voice = AppVoiceCoordinator(
          navigatorKey: GlobalKey<NavigatorState>(),
          client: StatusClient(),
          speech: SilentSpeech(),
          statusApi: api,
          statusSpeech: OfflineSpeech(),
          executor: CooldownExecutor(),
          preferences: AppVoicePreferences(),
        );
        try {
          await voice.toggle();
          await voice.queryOperationalStatus('冷卻還有多久');
          await Future<void>.delayed(const Duration(milliseconds: 2300));
          expect(reads, 1);
          final notices = voice.conversation.where(
            (e) => e.text.contains('後端已確認冷卻結束'),
          );
          expect(notices.length, unavailable ? 0 : 1);
          await Future<void>.delayed(const Duration(milliseconds: 1100));
          expect(reads, 1);
          expect(
            voice.conversation
                .where((e) => e.text.contains('後端已確認冷卻結束'))
                .length,
            unavailable ? 0 : 1,
          );
        } finally {
          await voice.stopAndCollapse();
          voice.dispose();
          AppSession.instance.user = previousUser;
          AppSession.instance.profileReady = previousReady;
          AppSession.instance.mode = previousMode;
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  test(
    'zero quota enters query-only mode without creating cloud session or reconnecting',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final previousUser = AppSession.instance.user;
      final previousReady = AppSession.instance.profileReady;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = {r'$id': 'status-owner'};
      AppSession.instance.profileReady = true;
      AppSession.instance.mode = SessionMode.online;
      SharedPreferences.setMockInitialValues({
        'app_voice_consent_test-status': true,
      });
      final client = StatusClient();
      final api = FakeStatus()..balance = quota(0, exhausted: true);
      final voice = AppVoiceCoordinator(
        navigatorKey: GlobalKey<NavigatorState>(),
        client: client,
        speech: SilentSpeech(),
        statusApi: api,
        statusSpeech: OfflineSpeech(),
        preferences: AppVoicePreferences(),
      );
      try {
        await voice.toggle();
        expect(voice.statusOnlyMode, isTrue);
        expect(client.connections, 0);
        client.controller.add(const AppVoiceEvent('closed'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(client.connections, 0);
        await voice.queryOperationalStatus('剩餘額度');
        expect(voice.assistantReply, contains('已用完'));
        await voice.queryOperationalStatus('恢復語音');
        expect(voice.statusOnlyMode, isTrue);
        expect(client.connections, 0);
        await voice.queryOperationalStatus('幫我傳送訊息給小安');
        expect(voice.assistantReply, contains('狀態模式可查'));
        expect(client.connections, 0);
      } finally {
        await voice.stopAndCollapse();
        voice.dispose();
        AppSession.instance.user = previousUser;
        AppSession.instance.profileReady = previousReady;
        AppSession.instance.mode = previousMode;
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'status mode keeps voice entry without status text input or query buttons',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final key = GlobalKey<NavigatorState>();
      final voice =
          AppVoiceCoordinator(
              navigatorKey: key,
              client: StatusClient(),
              speech: SilentSpeech(),
              statusSpeech: OfflineSpeech(),
              preferences: AppVoicePreferences(),
            )
            ..expanded = true
            ..statusOnlyMode = true
            ..quotaSnapshot = quota(0, exhausted: true);
      addTearDown(voice.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: AppVoiceAssistantOverlay(
            navigatorKey: key,
            coordinator: voice,
            debugForceVisible: true,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('app_voice_expand')));
      await tester.pump();
      expect(find.byKey(const Key('voice_status_text')), findsNothing);
      expect(find.byKey(const Key('voice_operational_status')), findsNothing);
      expect(find.text('剩餘額度'), findsNothing);
      expect(find.text('冷卻還有多久'), findsNothing);
      expect(find.text('剛剛有送出嗎'), findsNothing);
      expect(find.byTooltip('重新開啟麥克風'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
