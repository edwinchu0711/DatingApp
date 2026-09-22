import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/pages/personality_chat_page.dart';
import 'package:dating_app/pages/register_page.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/cache/app_cache.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/onboarding_access_controller.dart';
import 'package:dating_app/theme/app_theme.dart';
import 'package:dating_app/widgets/chat_composer_input.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_cache_store.dart';

const legacyOpening = '我們不用像填問卷。先跟我說說：你通常會被什麼樣的人、什麼樣的相處節奏吸引？';
const customQuestion = '爬山遇到沒走過的路線時，你通常會怎麼安排？';

class ProfileAuth implements AuthService {
  final String userId;
  final String? interest;
  ProfileAuth(this.userId, {this.interest = '爬山'});

  models.User get owner => models.User.fromMap({
    r'$id': userId,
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
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap({
    r'$id': userId,
    if (interest != null) 'interest': interest,
  });

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

http.Response reply(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

MatchmakingApiService profileApi(
  Future<http.Response> Function(http.Request) onChat, {
  List<Map<String, dynamic>> history = const [],
}) => MatchmakingApiService(
  baseUrl: 'https://service.misproject.us.ci',
  client: MockClient((request) async {
    if (request.url.path == '/api/init') {
      return reply({'is_complete': false});
    }
    if (request.url.path == '/api/chat/messages/big_five') {
      return reply({'messages': history});
    }
    if (request.url.path == '/api/chat') {
      return onChat(request);
    }
    fail(
      'Unexpected request in offline test: ${request.method} ${request.url.path}',
    );
  }),
);

Future<void> mountProfile(
  WidgetTester tester,
  ProfileAuth auth,
  MatchmakingApiService api,
) async {
  AppCache.instanceForTesting ??= AppCache(store: MemoryCacheStore());
  AppSession.instance.user = auth.owner.toMap();
  AppSession.instance.mode = SessionMode.online;
  AppCache.instance.allow(auth.userId);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        home: PersonalityChatPage(
          forceOnboarding: true,
          authService: auth,
          apiService: api,
        ),
      ),
    ),
  );
  for (var frame = 0; frame < 8; frame++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> finishTyping(WidgetTester tester) async {
  for (var frame = 0; frame < 90; frame++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> closeProfile(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
  AppSession.instance.user = null;
  AppSession.instance.mode = SessionMode.signedOut;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory cookieDirectory;
  setUpAll(() {
    cookieDirectory = Directory.systemTemp.createTempSync(
      'ayue-onboarding-widget-',
    );
  });
  tearDownAll(() async {
    await cookieDirectory.delete(recursive: true);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppCache.instanceForTesting = null;
    // All Appwrite/cached files stay in the test-created temporary directory.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cookieDirectory.path,
        );
  });

  tearDown(() {
    AppCache.instanceForTesting = null;
  });

  testWidgets(
    'waits for one interest-based question without the canned prompt',
    (tester) async {
      final response = Completer<http.Response>();
      var calls = 0;
      final api = profileApi((request) {
        calls++;
        final body = jsonDecode(request.body) as Map;
        expect(body['initial_interest'], '爬山');
        expect(body['message'], '');
        expect(body['initialize'], true);
        expect(body.containsKey('client_message_id'), false);
        return response.future;
      });
      await mountProfile(tester, ProfileAuth('first-question'), api);
      expect(calls, 1);
      expect(find.textContaining('你通常會被什麼樣的人'), findsNothing);
      expect(find.text(customQuestion), findsNothing);
      response.complete(reply({'reply': customQuestion, 'is_complete': false}));
      await finishTyping(tester);
      expect(find.text(customQuestion), findsOneWidget);
      expect(find.textContaining('你通常會被什麼樣的人'), findsNothing);
      expect(find.textContaining('我平常的興趣與休閒活動是'), findsNothing);
      expect(calls, 1);
      await closeProfile(tester);
    },
  );

  testWidgets(
    'thinking bubble disappears as soon as the AI reply starts typing',
    (tester) async {
      final response = Completer<http.Response>();
      final api = profileApi((_) => response.future);

      await mountProfile(tester, ProfileAuth('thinking-to-typing'), api);
      expect(find.text('阿月正在想怎麼更貼近你'), findsOneWidget);

      response.complete(reply({'reply': customQuestion, 'is_complete': false}));
      await tester.pump();

      expect(find.text('阿月正在想怎麼更貼近你'), findsNothing);
      expect(find.byType(ChatComposerInput), findsOneWidget);
      await closeProfile(tester);
    },
  );

  testWidgets('onboarding composer matches the regular chat sizing contract', (
    tester,
  ) async {
    final api = profileApi(
      (_) async => reply({'reply': customQuestion, 'is_complete': false}),
    );
    await mountProfile(tester, ProfileAuth('composer-parity'), api);
    await finishTyping(tester);

    final composerFinder = find.byKey(const Key('personality_composer_input'));
    final composer = tester.widget<ChatComposerInput>(composerFinder);
    final composerContext = tester.element(composerFinder);
    expect(
      composer.contentPadding,
      ChatComposerInput.adaptivePadding(composerContext, isDrift: true),
    );
    expect(composer.borderWidth, 2);
    expect(composer.borderColor, isNotNull);

    final inputArea = tester.widget<Container>(
      find.byKey(const Key('personality_input_area')),
    );
    expect(inputArea.padding, const EdgeInsets.fromLTRB(12, 6, 12, 6));

    final sendButton = tester.widget<GlowButton>(
      find.byKey(const Key('personality_send_button')),
    );
    expect(sendButton.height, 38);
    expect(sendButton.radius, 18);
    expect(sendButton.padding, const EdgeInsets.symmetric(horizontal: 10));
    await closeProfile(tester);
  });

  testWidgets(
    'forced onboarding unlocks only after a committed response and destination choice',
    (tester) async {
      const owner = 'committed-onboarding';
      OnboardingAccessController.instance.requireFor(owner);
      addTearDown(OnboardingAccessController.instance.reset);
      final api = profileApi((request) async {
        final body = jsonDecode(request.body) as Map;
        if (body['initialize'] == true) {
          return reply({'reply': customQuestion, 'is_complete': false});
        }
        expect(body['message'], '確認');
        return reply({'reply': '好，新的探索結果已套用。', 'is_complete': true});
      });

      await mountProfile(tester, ProfileAuth(owner), api);
      await finishTyping(tester);
      await tester.enterText(find.byType(TextField), '確認');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await finishTyping(tester);

      expect(find.text('你的第一版個性分析完成了'), findsOneWidget);
      expect(
        OnboardingAccessController.instance.normalNavigationAllowed,
        isFalse,
      );

      await tester.tap(find.text('回到配對頁'));
      await tester.pump();

      expect(
        OnboardingAccessController.instance.normalNavigationAllowed,
        isTrue,
      );
      await closeProfile(tester);
    },
  );

  testWidgets(
    'reopening before answering keeps the first question without another request',
    (tester) async {
      var calls = 0;
      Future<http.Response> answer(http.Request _) async {
        calls++;
        return reply({'reply': customQuestion, 'is_complete': false});
      }

      final auth = ProfileAuth('reopen-first-question');
      await mountProfile(tester, auth, profileApi(answer));
      await finishTyping(tester);
      expect(find.text(customQuestion), findsOneWidget);
      await closeProfile(tester);
      // Recreate the cache reader too: the serialized question must survive,
      // not just a widget's or repository's in-memory snapshot.
      AppCache.instanceForTesting = AppCache(store: AppCache.instance.store);
      await mountProfile(tester, auth, profileApi(answer));
      await finishTyping(tester);
      expect(find.text(customQuestion), findsOneWidget);
      expect(calls, 1);
      await closeProfile(tester);
    },
  );

  testWidgets('old unanswered placeholder is removed from cached history', (
    tester,
  ) async {
    const id = 'legacy-first-question';
    SharedPreferences.setMockInitialValues({
      'personality_chat_history_${id}_big_five': jsonEncode([
        {'text': legacyOpening, 'isMe': false},
        {'text': customQuestion, 'isMe': false},
      ]),
    });
    final api = profileApi(
      (_) async => throw StateError('Must not regenerate saved question'),
    );
    await mountProfile(tester, ProfileAuth(id), api);
    await finishTyping(tester);
    expect(find.textContaining('你通常會被什麼樣的人'), findsNothing);
    expect(find.text(customQuestion), findsOneWidget);
    await closeProfile(tester);
  });

  testWidgets('already answered conversation history is not deleted', (
    tester,
  ) async {
    const id = 'answered-old-question';
    SharedPreferences.setMockInitialValues({
      'personality_chat_history_${id}_big_five': jsonEncode([
        {'text': legacyOpening, 'isMe': false},
        {'text': '我喜歡自在的相處節奏', 'isMe': true},
      ]),
    });
    final api = profileApi(
      (_) async => throw StateError('Must not start again'),
    );
    await mountProfile(tester, ProfileAuth(id), api);
    await finishTyping(tester);
    expect(find.textContaining('你通常會被什麼樣的人'), findsOneWidget);
    expect(find.text('我喜歡自在的相處節奏'), findsOneWidget);
    await closeProfile(tester);
  });

  testWidgets(
    'no saved interest initializes one server-owned question without fabricated interests',
    (tester) async {
      var calls = 0;
      final api = profileApi((request) async {
        calls++;
        final body = jsonDecode(request.body) as Map;
        expect(body['initialize'], true);
        expect(body.containsKey('initial_interest'), false);
        return reply({'reply': '平常有空的時候，你最喜歡做什麼？', 'is_complete': false});
      });
      await mountProfile(
        tester,
        ProfileAuth('missing-interest', interest: null),
        api,
      );
      await finishTyping(tester);
      expect(find.text('平常有空的時候，你最喜歡做什麼？'), findsOneWidget);
      expect(calls, 1);
      await closeProfile(tester);
    },
  );

  testWidgets(
    'failed first question has an explicit retry and no extra opening',
    (tester) async {
      var calls = 0;
      final api = profileApi((_) async {
        calls++;
        return calls == 1
            ? reply({'detail': 'stub offline'}, 503)
            : reply({'reply': customQuestion, 'is_complete': false});
      });
      await mountProfile(tester, ProfileAuth('retry-first-question'), api);
      await finishTyping(tester);
      expect(find.text('重新取得第一個問題'), findsOneWidget);
      expect(find.textContaining('你通常會被什麼樣的人'), findsNothing);
      await tester.tap(find.text('重新取得第一個問題'));
      await finishTyping(tester);
      expect(calls, 2);
      expect(find.text(customQuestion), findsOneWidget);
      expect(find.text('重新取得第一個問題'), findsNothing);
      await closeProfile(tester);
    },
  );

  testWidgets(
    'provider failure keeps the answer editable and retries the same ID without an error bubble',
    (tester) async {
      var answers = 0;
      final ids = <String>[];
      const answer = '我會先查路線再出門';
      const failure = '阿月的回覆服務暫時無法完成，請稍後重試。';
      final api = profileApi((request) async {
        final body = jsonDecode(request.body) as Map;
        if (body['initialize'] == true) {
          return reply({'reply': customQuestion, 'is_complete': false});
        }
        answers++;
        ids.add(body['client_message_id'] as String);
        expect(body['message'], answer);
        return answers == 1
            ? reply({
                'status': 'error',
                'error_code': 'rate_limited',
                'retryable': true,
                'reply': failure,
                'is_complete': false,
              })
            : reply({
                'status': 'success',
                'reply': '遇到臨時下雨，你會怎麼調整？',
                'is_complete': false,
              });
      });
      const owner = 'provider-retry';
      await mountProfile(tester, ProfileAuth(owner), api);
      await finishTyping(tester);
      await tester.enterText(find.byType(TextField), answer);
      await tester.tap(find.byIcon(Icons.send_rounded));
      await finishTyping(tester);
      expect(find.byKey(const Key('assessment_request_error')), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        answer,
      );
      final cached = await MessageCache().load(
        owner,
        'personality-state:big_five',
      );
      expect(jsonEncode(cached), isNot(contains(failure)));
      expect(jsonEncode(cached), isNot(contains(answer)));
      await tester.tap(find.byKey(const Key('assessment_retry')));
      await finishTyping(tester);
      expect(ids, hasLength(2));
      expect(ids[0], ids[1]);
      expect(find.text(answer), findsOneWidget);
      expect(find.text('遇到臨時下雨，你會怎麼調整？'), findsOneWidget);
      expect(find.byKey(const Key('assessment_request_error')), findsNothing);
      await closeProfile(tester);
    },
  );

  testWidgets(
    'onboarding pauses with saved history and resumes without bypassing the gate',
    (tester) async {
      const owner = 'pause-onboarding';
      var calls = 0;
      final api = profileApi((_) async {
        calls++;
        return reply({'reply': customQuestion, 'is_complete': false});
      });
      OnboardingAccessController.instance.requireFor(owner);
      await mountProfile(tester, ProfileAuth(owner), api);
      await finishTyping(tester);
      await tester.enterText(find.byType(TextField), '還沒送出的草稿');
      await tester.tap(find.byKey(const Key('pause_onboarding')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('初次對話已暫停'), findsOneWidget);
      expect(
        OnboardingAccessController.instance.state,
        OnboardingAccessState.required,
      );
      final saved = await MessageCache().load(
        owner,
        'personality-state:big_five',
      );
      expect(jsonEncode(saved), contains(customQuestion));
      expect(jsonEncode(saved), isNot(contains('還沒送出的草稿')));
      await tester.tap(find.byKey(const Key('resume_onboarding')));
      await tester.pump();
      expect(find.text(customQuestion), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '還沒送出的草稿',
      );
      expect(calls, 1);
      expect(
        OnboardingAccessController.instance.state,
        OnboardingAccessState.required,
      );
      await closeProfile(tester);
      OnboardingAccessController.instance.reset();
    },
  );

  testWidgets(
    'registration asks about usual interests with concrete examples',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: RegisterPage()));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('interest_field')), findsOneWidget);
      expect(find.text('平常的興趣與休閒活動'), findsOneWidget);
      expect(find.text('例如：平常喜歡看電影、爬山或做甜點'), findsOneWidget);
      expect(find.text('最近在意的事'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
