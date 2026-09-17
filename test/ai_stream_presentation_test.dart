import 'dart:async';
import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/ayue_calendar_page.dart';
import 'package:dating_app/pages/match_chat_page.dart';
import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/services/app_voice/app_voice_scope.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/google_calendar_connection_controller.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/push_notification_service.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/chat_composer_input.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/cache_bridge_fixture.dart';
import 'support/memory_cache_store.dart';
import 'support/fake_google_calendar_gateway.dart';

class _StreamAuth implements AuthService {
  models.User get owner => models.User.fromMap({
    r'$id': 'owner',
    'name': '測試使用者',
    'status': true,
    'emailVerification': false,
    'phoneVerification': false,
    'mfa': false,
    'prefs': <String, dynamic>{},
    'targets': <dynamic>[],
  });

  @override
  Future<models.User?> getCurrentUser() async => owner;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

class _StreamClient extends http.BaseClient {
  final tokens = StreamController<List<int>>();
  final sent = <Map<String, dynamic>>[];

  void event(Map<String, dynamic> value) {
    tokens.add(utf8.encode('${jsonEncode(value)}\n'));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path.endsWith('/direct_chat/stream') ||
        path.endsWith('/mediator/private/stream')) {
      final requestBody =
          jsonDecode(await request.finalize().bytesToString())
              as Map<String, dynamic>;
      sent.add(requestBody);
      if (sent.length == 1) {
        return http.StreamedResponse(
          tokens.stream,
          200,
          headers: {'content-type': 'application/x-ndjson'},
        );
      }
      final isChoiceConfirmation =
          requestBody['choice_action']?.toString() == 'confirm';
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {
                'reply': isChoiceConfirmation ? '確認完成。' : '你們也聊過旅行。',
                'calendar_state_changed': isChoiceConfirmation,
                if (isChoiceConfirmation) 'choice_resolution': {'id': 'choice-1', 'state': 'confirmed', 'selected': 'confirm', 'expires_at': 0, 'confirm_label': '確認安排', 'cancel_label': '先不套用'},
              },
            })}\n',
          ),
        ),
        200,
      );
    }
    final body = {
      'messages': <Object>[
        {
          'id': 'old-ai',
          'sender_id': 'ai_assistant',
          'content': '舊回答保持原位。',
          'timestamp': 1,
        },
      ],
      'contacts': <Object>[],
      'has_more': false,
      'ai_room': {'room_id': 'test-room', 'title': '測試對話'},
      'rooms': [
        {'room_id': 'test-room', 'title': '測試對話'},
      ],
      'search': {'status': 'idle'},
      'has_new': false,
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

Future<void> _pump(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

Future<void> _reveal(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Finder _assistantText() => find.byWidgetPredicate(
  (widget) =>
      widget is MarkdownMessageText &&
      widget.assistant &&
      widget.text.startsWith('你好'),
);

Key _bubbleKey(WidgetTester tester) => tester
    .widget(
      find
          .ancestor(
            of: _assistantText(),
            matching: find.byWidgetPredicate(
              (widget) => widget.key is ValueKey<Object>,
            ),
          )
          .first,
    )
    .key!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('ACTIVITY_GOLDENS')) {
    setUpAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => '/tmp',
          );
      await (FontLoader(
        'NotoSansTC',
      )..addFont(rootBundle.load('assets/fonts/NotoSansTC.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
  }
  for (final private in [false, true]) {
    for (final corrected in [false, true]) {
      testWidgets(
        '${private ? 'private stream stays in one bubble' : 'public stream keeps activity visible until final'} with ${corrected ? 'corrected' : 'identical'} canonical text',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          prepareCacheBridgeFixture();
          SharedPreferences.setMockInitialValues({});
          final previousCache = AppCache.instanceForTesting;
          final previousUser = AppSession.instance.user;
          final previousMode = AppSession.instance.mode;
          AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
          final auth = _StreamAuth();
          AppSession.instance.epoch++;
          AppSession.instance.user = auth.owner.toMap();
          AppSession.instance.mode = SessionMode.online;
          final client = _StreamClient();
          addTearDown(() {
            AppSession.instance.epoch++;
            AppCache.instanceForTesting = previousCache;
            AppSession.instance.user = previousUser;
            AppSession.instance.mode = previousMode;
            PushNotificationService.instance.didChangeAppLifecycleState(
              AppLifecycleState.paused,
            );
          });

          await http.runWithClient(() async {
            final api = AyueV3ApiService(
              client: client,
              agentJwtProvider: () async => 'test-owner-jwt',
            );
            final matchmaking = MatchmakingApiService(client: client);
            await tester.pumpWidget(
              MaterialApp(
                theme:
                    AppTheme.getThemeData(
                      corrected ? ThemeType.etherealDrift : ThemeType.light,
                    ).copyWith(
                      textTheme: AppTheme.getThemeData(
                        corrected ? ThemeType.etherealDrift : ThemeType.light,
                      ).textTheme.apply(fontFamily: 'NotoSansTC'),
                    ),
                home: private
                    ? MediatorPrivateChatPage(
                        currentUserId: 'owner',
                        otherUserId: 'other',
                        otherUserName: '朋友',
                        ayueV3Service: api,
                        matchmakingService: matchmaking,
                      )
                    : MatchChatPage(
                        aiRoomId: 'test-room',
                        authService: auth,
                        ayueV3Service: api,
                        matchmakingService: matchmaking,
                      ),
              ),
            );
            await _pump(tester);
            await tester.pump(const Duration(milliseconds: 350));
            final oldFinder = find.byWidgetPredicate(
              (widget) =>
                  widget is MarkdownMessageText && widget.text == '舊回答保持原位。',
            );
            expect(oldFinder, findsOneWidget);
            final oldElement = tester.element(oldFinder);
            final oldRenderer = find.descendant(
              of: oldFinder,
              matching: find.byType(MarkdownBody),
            );
            final oldRendererElement = tester.element(oldRenderer);
            void expectOldRetained() {
              expect(tester.element(oldFinder), same(oldElement));
              expect(tester.element(oldRenderer), same(oldRendererElement));
            }

            await tester.enterText(find.byType(TextField).last, '幫我看看');
            final composer = tester.widget<ChatComposerInput>(
              find.byType(ChatComposerInput),
            );
            composer.onSubmitted!('幫我看看');
            await _pump(tester);
            expect(client.sent, hasLength(1));
            expectOldRetained();

            if (!private) {
              client.event({
                'type': 'run_started',
                'agent_run_id': 'activity-run',
              });
              await tester.pump(const Duration(milliseconds: 350));
              await _pump(tester);
              expect(find.text('阿月的小腦袋轉轉中'), findsOneWidget);
              expect(find.text('收到～讓我轉一下小腦袋。'), findsOneWidget);
              expect(
                find.ancestor(
                  of: find.byKey(const ValueKey<String>('ayue_activity_log')),
                  matching: find.byType(GlassCard),
                ),
                findsNothing,
              );

              client.event({
                'type': 'tool_started',
                'agent_run_id': 'activity-run',
                'text': '阿月正在確認你的行事曆…',
              });
              await _pump(tester);
              expect(find.text('我正在確認你的行事曆…'), findsOneWidget);

              client.event({
                'type': 'tool_finished',
                'agent_run_id': 'activity-run',
                'outcome': 'ok',
              });
              await _pump(tester);
              expect(find.text('這一步查完啦，我整理一下～'), findsOneWidget);
              final activity = find.byKey(
                const ValueKey<String>('ayue_activity_log'),
              );
              expect(tester.getSize(activity).width, lessThanOrEqualTo(320));
              expect(tester.getSize(activity).height, lessThan(150));
              final box =
                  tester.widget<Container>(activity).decoration!
                      as BoxDecoration;
              expect(
                box.color,
                DreamyColors.bubbleAI(tester.element(activity)),
              );
              if (const bool.fromEnvironment('ACTIVITY_GOLDENS')) {
                await tester.runAsync(() async {
                  await precacheImage(
                    const AssetImage(
                      'assets/images/otter_background_light2.webp',
                    ),
                    tester.element(activity),
                  );
                });
                await tester.pump();
                await expectLater(
                  find.byType(MatchChatPage),
                  matchesGoldenFile(
                    '../../artifacts/agent-activity-v3-${corrected ? 'drift' : 'light'}.png',
                  ),
                );
              }
            }

            client.event({'type': 'token', 'text': '你好，問卷可以'});
            await _pump(tester);
            final earlyText = find.byWidgetPredicate(
              (widget) =>
                  widget is MarkdownMessageText &&
                  widget.assistant &&
                  widget.text.startsWith('你'),
            );
            expect(earlyText, findsOneWidget);
            expect(
              tester.widget<MarkdownMessageText>(earlyText).text.length,
              lessThan('你好，問卷可以'.length),
            );
            await _reveal(tester);
            expect(_assistantText(), findsOneWidget);
            expectOldRetained();
            final textElement = tester.element(_assistantText());
            final rendererFinder = find.descendant(
              of: _assistantText(),
              matching: find.byType(MarkdownBody),
            );
            expect(rendererFinder, findsOneWidget);
            final rendererElement = tester.element(rendererFinder);
            final bubbleKey = _bubbleKey(tester);
            expect(
              tester.widget<MarkdownMessageText>(_assistantText()).text,
              private ? '你好，問卷可以' : '你好，聊天可以',
            );
            expect(
              find.text('阿月的小腦袋轉轉中'),
              private ? findsNothing : findsOneWidget,
            );
            if (!private) {
              expect(
                find.descendant(
                  of: find.byKey(const ValueKey<String>('ayue_activity_log')),
                  matching: _assistantText(),
                ),
                findsOneWidget,
              );
              if (const bool.fromEnvironment('ACTIVITY_GOLDENS')) {
                await expectLater(
                  find.byType(MatchChatPage),
                  matchesGoldenFile(
                    '../../artifacts/agent-active-answer-v4-${corrected ? 'drift' : 'light'}.png',
                  ),
                );
              }
            }

            await tester.pump(const Duration(milliseconds: 350));
            expect(
              tester.widget<MarkdownMessageText>(_assistantText()).text,
              private ? '你好，問卷可以' : '你好，聊天可以',
            );
            expect(
              find.byType(TypingIndicator),
              private ? findsNothing : findsOneWidget,
            );
            client.event({'type': 'token', 'text': '慢慢聊。\n\n**第二段**'});
            await _pump(tester);
            if (!corrected) await _reveal(tester);
            expect(tester.element(_assistantText()), same(textElement));
            expect(tester.element(rendererFinder), same(rendererElement));

            final firstParagraph = corrected ? '你好，問卷可以一起看。' : '你好，問卷可以慢慢聊。';
            final canonical = '$firstParagraph\n\n**第二段**';
            client.event({
              'type': 'final',
              'response': {
                'reply': canonical,
                'messages': [firstParagraph, '**第二段**'],
                'choice_prompt': {
                  'id': 'choice-1',
                  'state': 'pending',
                  'expires_at': 0,
                  'confirm_label': '確認安排',
                  'cancel_label': '先不套用',
                },
              },
            });
            // The final event is authoritative even before the transport
            // closes; completion must not wait for another network event.
            await tester.runAsync(() async {
              await Future<void>.delayed(Duration.zero);
            });
            await _pump(tester);
            await _reveal(tester);
            expect(_assistantText(), findsOneWidget);
            expect(
              tester.widget<MarkdownMessageText>(_assistantText()).text,
              private ? canonical : canonical.replaceAll('問卷', '聊天'),
            );
            final completedTextElement = tester.element(_assistantText());
            final completedRendererElement = tester.element(rendererFinder);
            final completedBubbleKey = _bubbleKey(tester);
            if (private) {
              expect(completedTextElement, same(textElement));
              expect(completedRendererElement, same(rendererElement));
              expect(completedBubbleKey, bubbleKey);
            } else {
              expect(completedTextElement, isNot(same(textElement)));
              expect(completedRendererElement, isNot(same(rendererElement)));
              expect(completedBubbleKey, isNot(bubbleKey));
              expect(find.text('阿月的小腦袋轉轉中'), findsNothing);
              expect(find.byType(TypingIndicator), findsNothing);
            }
            expectOldRetained();
            expect(find.text('確認安排'), findsOneWidget);
            expect(find.text('先不套用'), findsOneWidget);
            unawaited(client.tokens.close());

            await tester.tap(find.text('確認安排'));
            await tester.runAsync(() async {
              await Future<void>.delayed(Duration.zero);
            });
            await _pump(tester);
            expect(client.sent, hasLength(2));
            expect(client.sent.last['choice_id'], 'choice-1');
            expect(client.sent.last['choice_action'], 'confirm');
            expect(find.text('已選擇：確認安排'), findsOneWidget);
            expect(
              tester.element(_assistantText()),
              same(completedTextElement),
            );
            expect(_bubbleKey(tester), completedBubbleKey);
            expectOldRetained();
            await tester.pumpWidget(const SizedBox.shrink());
            PushNotificationService.instance.didChangeAppLifecycleState(
              AppLifecycleState.paused,
            );
            await tester.pump(const Duration(seconds: 4));
            expect(tester.takeException(), isNull);
          }, () => client);
        },
      );
    }
  }

  testWidgets(
    'initial voice question uses the public Ayue stream and returns its reply',
    (tester) async {
      prepareCacheBridgeFixture();
      SharedPreferences.setMockInitialValues({});
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      final previousGoogleController =
          GoogleCalendarConnectionController.instanceForTesting;
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      final auth = _StreamAuth();
      AppSession.instance.epoch++;
      AppSession.instance.user = auth.owner.toMap();
      AppSession.instance.mode = SessionMode.online;
      GoogleCalendarConnectionController.instanceForTesting =
          GoogleCalendarConnectionController(
            gateway: FakeGoogleCalendarGateway(),
          );
      final client = _StreamClient();
      String? spokenReply;
      String? spokenError;
      AyueV3FinalResponse? canonicalResponse;
      addTearDown(() {
        AppSession.instance.epoch++;
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
        GoogleCalendarConnectionController.instanceForTesting =
            previousGoogleController;
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(ThemeType.light),
            home: MatchChatPage(
              authService: auth,
              ayueV3Service: AyueV3ApiService(
                client: client,
                agentJwtProvider: () async => 'test-owner-jwt',
              ),
              matchmakingService: MatchmakingApiService(client: client),
              initialVoiceMessage: '我現在的配對進度如何？',
              onInitialVoiceReply: (value) => spokenReply = value,
              onInitialVoiceError: (value) => spokenError = value,
              onInitialVoiceResponse: (value) => canonicalResponse = value,
            ),
          ),
        );
        await _pump(tester);
        await tester.runAsync(() async {
          for (var index = 0; index < 20 && client.sent.isEmpty; index++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await _pump(tester);
        expect(client.sent, hasLength(1));
        expect(client.sent.single['message'], '我現在的配對進度如何？');
        expect(client.sent.single, isNot(contains('ai_room_id')));
        expect(AppVoiceScopeRegistry.instance.context.scope, 'ayue_public');

        client.event({
          'type': 'final',
          'response': {
            'reply': '目前正在幫你尋找合適的對象。',
            'choice_prompt': {
              'id': 'choice-1',
              'state': 'pending',
              'expires_at': 0,
              'confirm_label': '確認開始',
              'cancel_label': '取消',
            },
          },
        });
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await _pump(tester);
        expect(spokenReply, '目前正在幫你尋找合適的對象。');
        expect(spokenError, isNull);
        expect(canonicalResponse?.reply, spokenReply);

        final scope = AppVoiceScopeRegistry.instance.current!;
        late AppVoiceActionResult confirmation;
        await tester.runAsync(() async {
          confirmation = await scope.executeVoiceAction(
            const AppVoiceAction(
              actionId: 'voice-confirm-choice',
              intent: 'personality.explore',
              arguments: <String, dynamic>{'message': '那我們開始吧'},
              confirmed: true,
            ),
          );
        });
        await _pump(tester);
        expect(confirmation.success, isTrue, reason: confirmation.message);
        expect(client.sent, hasLength(2));
        expect(client.sent.last['message'], '');
        expect(client.sent.last['choice_id'], 'choice-1');
        expect(client.sent.last['choice_action'], 'confirm');
        expect(find.byType(AyueCalendarPage), findsOneWidget);
        unawaited(client.tokens.close());
        await tester.pumpWidget(const SizedBox.shrink());
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
        await tester.pump(const Duration(seconds: 4));
      }, () => client);
    },
  );

  testWidgets(
    'initial voice question uses Private Ayue and returns a natural reply',
    (tester) async {
      prepareCacheBridgeFixture();
      SharedPreferences.setMockInitialValues({});
      final previousCache = AppCache.instanceForTesting;
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppCache.instanceForTesting = AppCache(store: MemoryCacheStore());
      final auth = _StreamAuth();
      AppSession.instance.epoch++;
      AppSession.instance.user = auth.owner.toMap();
      AppSession.instance.mode = SessionMode.online;
      final client = _StreamClient();
      String? spokenReply;
      String? spokenError;
      AyueV3FinalResponse? canonicalResponse;
      addTearDown(() {
        AppSession.instance.epoch++;
        AppCache.instanceForTesting = previousCache;
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getThemeData(ThemeType.light),
            home: MediatorPrivateChatPage(
              currentUserId: 'owner',
              otherUserId: 'other',
              otherUserName: '朋友',
              ayueV3Service: AyueV3ApiService(
                client: client,
                agentJwtProvider: () async => 'test-owner-jwt',
              ),
              matchmakingService: MatchmakingApiService(client: client),
              initialVoiceMessage: '我們以前聊過籃球嗎？',
              onInitialVoiceReply: (value) => spokenReply = value,
              onInitialVoiceError: (value) => spokenError = value,
              onInitialVoiceResponse: (value) => canonicalResponse = value,
            ),
          ),
        );
        await _pump(tester);
        await tester.runAsync(() async {
          for (var index = 0; index < 30 && client.sent.isEmpty; index++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await _pump(tester);
        expect(client.sent, hasLength(1));
        expect(client.sent.single['message'], '我們以前聊過籃球嗎？');
        expect(AppVoiceScopeRegistry.instance.context.scope, 'ayue_private');

        client.event({
          'type': 'final',
          'response': {
            'reply': '你們之前聊過籃球，可以從最近看的比賽繼續。',
            'choice_prompt': {
              'id': 'choice-1',
              'state': 'pending',
              'expires_at': 0,
              'confirm_label': '確認安排',
              'cancel_label': '先不安排',
            },
          },
        });
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
        });
        await _pump(tester);
        expect(spokenReply, '你們之前聊過籃球，可以從最近看的比賽繼續。');
        expect(spokenError, isNull);
        expect(canonicalResponse?.reply, spokenReply);

        // Typing the confirmation must use the same choice endpoint as
        // tapping the card. It must not be saved as a new private question,
        // which would auto-cancel the pending choice and create a duplicate.
        final input = find.byType(TextField);
        expect(input, findsOneWidget);
        await tester.enterText(input, '確認');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.runAsync(() async {
          for (var index = 0; index < 30 && client.sent.length < 2; index++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await _pump(tester);
        expect(client.sent, hasLength(2));
        expect(client.sent[1]['message'], '');
        expect(client.sent[1]['choice_id'], 'choice-1');
        expect(client.sent[1]['choice_action'], 'confirm');
        expect(find.text('已選擇：確認安排'), findsOneWidget);

        final scope = AppVoiceScopeRegistry.instance.current!;
        late AppVoiceActionResult followUp;
        await tester.runAsync(() async {
          followUp = await scope.executeVoiceAction(
            const AppVoiceAction(
              actionId: 'private-voice-follow-up',
              intent: 'ayue.private_query',
              arguments: <String, dynamic>{
                'contact_name': '朋友',
                'question': '那旅行呢？',
              },
              confirmed: true,
            ),
          );
        });
        await _pump(tester);
        expect(followUp.success, isTrue, reason: followUp.message);
        expect(client.sent, hasLength(3));
        expect(client.sent.last['message'], '那旅行呢？');
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is MarkdownMessageText &&
                widget.assistant &&
                widget.text == '你們也聊過旅行。',
          ),
          findsOneWidget,
        );
        unawaited(client.tokens.close());
        await tester.pumpWidget(const SizedBox.shrink());
        PushNotificationService.instance.didChangeAppLifecycleState(
          AppLifecycleState.paused,
        );
        await tester.pump(const Duration(seconds: 4));
      }, () => client);
    },
  );
}
