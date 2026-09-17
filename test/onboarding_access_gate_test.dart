import 'dart:async';
import 'dart:convert';

import 'package:appwrite/models.dart' as models;
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/auth_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/services/onboarding_access_controller.dart';
import 'package:dating_app/widgets/authenticated_entry_gate.dart';
import 'package:dating_app/widgets/custom_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _GateAuth extends AuthService {
  final models.User owner;

  _GateAuth(String userId)
    : owner = models.User.fromMap({
        r'$id': userId,
        'name': '測試使用者',
        'email': 'owner@example.com',
        'status': true,
        'emailVerification': false,
        'phoneVerification': false,
        'mfa': false,
        'prefs': <String, dynamic>{},
        'targets': <dynamic>[],
      });

  @override
  Future<models.User?> refreshCurrentUser() async => owner;

  @override
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) async => models.Document.fromMap({r'$id': userId, 'name': owner.name});

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected auth call: ${invocation.memberName}');
}

http.Response _jsonResponse(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<void> _pumpAsyncFrames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  late Map<String, dynamic>? previousUser;
  late SessionMode previousMode;
  late bool previousProfileReady;

  setUp(() {
    previousUser = AppSession.instance.user;
    previousMode = AppSession.instance.mode;
    previousProfileReady = AppSession.instance.profileReady;
    OnboardingAccessController.instance.reset();
  });

  tearDown(() {
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
    AppSession.instance.profileReady = previousProfileReady;
    OnboardingAccessController.instance.reset();
  });

  Future<void> mountGate(
    WidgetTester tester, {
    required _GateAuth auth,
    required MatchmakingApiService api,
  }) async {
    AppSession.instance.user = auth.owner.toMap();
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.profileReady = true;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthenticatedEntryGate(
          authService: auth,
          matchmakingService: api,
          enableNotificationSideEffects: false,
          authenticatedBuilder: (context, state, user) => Scaffold(
            body: Text(
              state == OnboardingAccessState.complete
                  ? 'main-destination'
                  : 'onboarding-destination',
            ),
          ),
        ),
      ),
    );
    await _pumpAsyncFrames(tester);
  }

  testWidgets('live incomplete status forces onboarding for an existing user', (
    tester,
  ) async {
    var initCalls = 0;
    final api = MatchmakingApiService(
      baseUrl: 'https://service.misproject.us.ci',
      client: MockClient((request) async {
        expect(request.url.path, '/api/init');
        initCalls++;
        return _jsonResponse({'is_complete': false});
      }),
    );

    await mountGate(tester, auth: _GateAuth('incomplete-owner'), api: api);

    expect(initCalls, 1);
    expect(find.text('onboarding-destination'), findsOneWidget);
    expect(find.text('main-destination'), findsNothing);
    expect(
      OnboardingAccessController.instance.normalNavigationAllowed,
      isFalse,
    );
  });

  testWidgets('startup loading shows only the animated Loading.webp asset', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final auth = _GateAuth('loading-owner');
    final api = MatchmakingApiService(
      baseUrl: 'https://service.misproject.us.ci',
      client: MockClient((_) => response.future),
    );

    AppSession.instance.user = auth.owner.toMap();
    AppSession.instance.mode = SessionMode.online;
    AppSession.instance.profileReady = true;
    await tester.pumpWidget(
      MaterialApp(
        home: AuthenticatedEntryGate(
          authService: auth,
          matchmakingService: api,
          enableNotificationSideEffects: false,
          authenticatedBuilder: (context, state, user) =>
              const Scaffold(body: Text('main-destination')),
        ),
      ),
    );
    await _pumpAsyncFrames(tester);

    final indicator = tester.widget<AppLoadingIndicator>(
      find.byType(AppLoadingIndicator),
    );
    expect(indicator.showQuotes, isFalse);
    expect(indicator.size, 148);
    final animation = tester.widget<SpeedAnimatedImage>(
      find.byType(SpeedAnimatedImage),
    );
    expect(animation.assetPath, 'assets/animation/Loading.webp');
    expect(
      tester.getSize(find.byType(SpeedAnimatedImage)),
      const Size(148, 148),
    );
    expect(find.text('正在確認阿月對你的了解進度'), findsNothing);

    response.complete(_jsonResponse({'is_complete': true}));
    await _pumpAsyncFrames(tester);
    expect(find.text('main-destination'), findsOneWidget);
  });

  testWidgets('live completed status is the only path to normal content', (
    tester,
  ) async {
    final api = MatchmakingApiService(
      baseUrl: 'https://service.misproject.us.ci',
      client: MockClient((_) async => _jsonResponse({'is_complete': true})),
    );

    await mountGate(tester, auth: _GateAuth('complete-owner'), api: api);

    expect(find.text('main-destination'), findsOneWidget);
    expect(find.text('onboarding-destination'), findsNothing);
    expect(OnboardingAccessController.instance.normalNavigationAllowed, isTrue);
  });

  testWidgets(
    'verification failure blocks cached sessions until retry succeeds',
    (tester) async {
      var initCalls = 0;
      final api = MatchmakingApiService(
        baseUrl: 'https://service.misproject.us.ci',
        client: MockClient((_) async {
          initCalls++;
          return initCalls == 1
              ? _jsonResponse({'detail': 'temporarily unavailable'}, 503)
              : _jsonResponse({'is_complete': true});
        }),
      );

      await mountGate(tester, auth: _GateAuth('retry-owner'), api: api);

      expect(find.byKey(const Key('onboarding_gate_error')), findsOneWidget);
      expect(find.text('main-destination'), findsNothing);
      expect(
        OnboardingAccessController.instance.normalNavigationAllowed,
        isFalse,
      );

      await tester.tap(find.byKey(const Key('onboarding_gate_retry')));
      await _pumpAsyncFrames(tester);

      expect(initCalls, 2);
      expect(find.text('main-destination'), findsOneWidget);
      expect(find.byKey(const Key('onboarding_gate_error')), findsNothing);
    },
  );
}
