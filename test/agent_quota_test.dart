import 'package:dating_app/widgets/agent_quota_warning_dialog.dart';
import 'package:dating_app/widgets/custom_widgets/glass_widgets.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/appwrite_jwt_provider.dart';
import 'package:http/testing.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dating_app/services/agent_quota_service.dart';
import 'package:dating_app/pages/agent_quota_page.dart';

class FakeQuotaService extends AgentQuotaService {
  Map<String, dynamic> quota = {
    'infinity': false,
    'max_tokens': 150000,
    'remaining_tokens': 137500,
    'remaining_percent': 91.6667,
    'used_tokens': 12500,
    'daily_refill_tokens': 40000,
    'refill_time': '00:00',
    'matching_tokens': 10000,
    'private_tokens': 2000,
    'voice_tokens': 500,
  };
  String? enteredCode;
  @override
  Future<Map<String, dynamic>> load({bool forceFresh = false}) async =>
      Map.of(quota);
  @override
  Future<Map<String, dynamic>> redeem(String code) async {
    enteredCode = code;
    quota = {...quota, 'infinity': true};
    return {'status': 'redeemed', 'quota': quota};
  }
}

class RecordingQuotaService extends AgentQuotaService {
  String? warning;
  @override
  Future<void> warn(String message) async {
    warning = message;
  }
}

class _GateQuotaService extends AgentQuotaService {
  Map<String, dynamic> quota = {
    'infinity': false,
    'remaining_percent': 92,
    'used_tokens': 12500,
    'refill_time': '00:00',
    'matching_tokens': 10000,
    'private_tokens': 2000,
    'voice_tokens': 500,
  };
  bool blockLoad = false;
  Completer<Map<String, dynamic>>? loadGate;

  @override
  Future<Map<String, dynamic>> load({bool forceFresh = false}) async {
    if (blockLoad) return loadGate!.future;
    return Map.of(quota);
  }

  @override
  Future<Map<String, dynamic>> redeem(String code) async {
    quota = {...quota, 'infinity': true, 'remaining_percent': 100};
    return {'status': 'redeemed', 'quota': quota};
  }
}

class _QuotaClock {
  _QuotaClock(this.value);

  DateTime value;

  DateTime now() => value;
}

Map<String, dynamic> _quotaPayload({int remainingPercent = 92}) => {
  'infinity': false,
  'remaining_percent': remainingPercent,
  'used_tokens': 12500,
  'refill_time': '00:00',
  'matching_tokens': 10000,
  'private_tokens': 2000,
  'voice_tokens': 500,
};

http.Response _redeemResponse(Map<String, dynamic> quota) => http.Response(
  jsonEncode({'status': 'redeemed', 'quota': quota}),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

http.Response _quotaResponse(Map<String, dynamic> quota) => http.Response(
  jsonEncode(quota),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void _prepareQuotaSession() {
  final session = AppSession.instance;
  session.user = {'\$id': 'quota-owner'};
  session.mode = SessionMode.online;
  AppwriteJwtProvider.instanceForTesting = AppwriteJwtProvider(
    loader: () async => 'quota-test-token',
  );
}

void _resetQuotaSession() {
  AppwriteJwtProvider.instanceForTesting = null;
  AppSession.instance.user = null;
  AppSession.instance.mode = SessionMode.signedOut;
}

void main() {
  test('same-session initialize reuses the quota snapshot', () async {
    AppSession.instance.user = {'\$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    final token =
        'header.${base64Url.encode(utf8.encode(jsonEncode({'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000})))}.signature';
    AppwriteJwtProvider.instanceForTesting = AppwriteJwtProvider(
      loader: () async => token,
    );
    addTearDown(() {
      AppwriteJwtProvider.instanceForTesting = null;
      AppSession.instance.user = null;
      AppSession.instance.mode = SessionMode.signedOut;
    });
    var calls = 0;
    final service = AgentQuotaService(
      clientFactory: () => MockClient((request) async {
        calls++;
        expect(request.url.host, 'service.misproject.us.ci');
        expect(request.headers['Authorization'], 'Bearer $token');
        return http.Response(jsonEncode(FakeQuotaService().quota), 200);
      }),
    );
    await service.initialize();
    await service.initialize();
    expect(calls, 1);
  });

  test(
    'quota snapshot honors TTL, stale display and force fresh loads',
    () async {
      _prepareQuotaSession();
      addTearDown(_resetQuotaSession);
      final clock = _QuotaClock(DateTime(2026, 9, 22, 10));
      var calls = 0;
      final service = AgentQuotaService(
        clock: clock.now,
        clientFactory: () => MockClient((_) async {
          calls++;
          return _quotaResponse(_quotaPayload(remainingPercent: 90 + calls));
        }),
      );

      await service.load(forceFresh: true);
      await service.load();
      expect(calls, 1);
      expect(service.hasFreshSnapshot, isTrue);
      clock.value = clock.value.add(const Duration(seconds: 21));
      expect(service.cachedSnapshot?['remaining_percent'], 91);
      expect(service.hasFreshSnapshot, isFalse);
      await service.load();
      expect(calls, 2);
      await service.load(forceFresh: true);
      expect(calls, 3);
    },
  );

  test('concurrent force fresh loads share one request', () async {
    _prepareQuotaSession();
    addTearDown(_resetQuotaSession);
    final gate = Completer<http.Response>();
    var calls = 0;
    final service = AgentQuotaService(
      clientFactory: () => MockClient((_) async {
        calls++;
        return gate.future;
      }),
    );

    final first = service.load(forceFresh: true);
    await Future<void>.delayed(Duration.zero);
    final second = service.load(forceFresh: true);
    expect(calls, 1);
    gate.complete(_quotaResponse(_quotaPayload()));
    await Future.wait([first, second]);
    expect(calls, 1);
  });

  test('usage invalidation forces the next load to reach the server', () async {
    _prepareQuotaSession();
    addTearDown(_resetQuotaSession);
    var calls = 0;
    final service = AgentQuotaService(
      clientFactory: () => MockClient((_) async {
        calls++;
        return _quotaResponse(_quotaPayload(remainingPercent: 80 - calls));
      }),
    );

    await service.load(forceFresh: true);
    expect(service.cachedSnapshot, isNotNull);
    service.changed();
    expect(service.cachedSnapshot, isNull);
    await service.load();
    expect(calls, 2);
  });

  test('offline or signed-out sessions cannot read a prior snapshot', () async {
    _prepareQuotaSession();
    addTearDown(_resetQuotaSession);
    final service = AgentQuotaService(
      clientFactory: () =>
          MockClient((_) async => _quotaResponse(_quotaPayload())),
    );

    await service.load(forceFresh: true);
    expect(service.cachedSnapshot, isNotNull);
    AppSession.instance.mode = SessionMode.offline;
    expect(service.cachedSnapshot, isNull);
    AppSession.instance.mode = SessionMode.signedOut;
    expect(service.hasFreshSnapshot, isFalse);
  });

  testWidgets('quota page reuses a fresh login snapshot before refreshing', (
    tester,
  ) async {
    _prepareQuotaSession();
    addTearDown(_resetQuotaSession);
    var calls = 0;
    final service = AgentQuotaService(
      clientFactory: () => MockClient((_) async {
        calls++;
        return _quotaResponse(_quotaPayload(remainingPercent: 88));
      }),
    );
    await service.initialize();
    await tester.pumpWidget(
      MaterialApp(home: AgentQuotaPage(service: service)),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('88%'), findsOneWidget);
  });

  test('late GET cannot overwrite a successful redeem snapshot', () async {
    _prepareQuotaSession();
    addTearDown(_resetQuotaSession);
    final gate = Completer<http.Response>();
    final service = AgentQuotaService(
      clientFactory: () => MockClient((request) async {
        if (request.method == 'GET') return gate.future;
        return _redeemResponse(_quotaPayload(remainingPercent: 95));
      }),
    );

    final lateLoad = service.load(forceFresh: true);
    await Future<void>.delayed(Duration.zero);
    final result = await service.redeem('fresh-code');
    expect(result['quota'], isA<Map>());
    expect(service.cachedSnapshot?['remaining_percent'], 95);
    gate.complete(_quotaResponse(_quotaPayload(remainingPercent: 10)));
    await lateLoad;
    expect(service.cachedSnapshot?['remaining_percent'], 95);
  });

  test(
    'late response from a different account is rejected and not cached',
    () async {
      _prepareQuotaSession();
      addTearDown(_resetQuotaSession);
      final gate = Completer<http.Response>();
      final service = AgentQuotaService(
        clientFactory: () => MockClient((_) async => gate.future),
      );

      final lateLoad = service.load(forceFresh: true);
      await Future<void>.delayed(Duration.zero);
      AppSession.instance.user = {'\$id': 'different-owner'};
      gate.complete(_quotaResponse(_quotaPayload()));
      await expectLater(lateLoad, throwsA(isA<StateError>()));
      expect(service.cachedSnapshot, isNull);
    },
  );

  test('profile name sync uses the dedicated quota endpoint', () async {
    AppSession.instance.user = {'\$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    final token =
        'header.${base64Url.encode(utf8.encode(jsonEncode({'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000})))}.signature';
    AppwriteJwtProvider.instanceForTesting = AppwriteJwtProvider(
      loader: () async => token,
    );
    addTearDown(() {
      AppwriteJwtProvider.instanceForTesting = null;
      AppSession.instance.user = null;
      AppSession.instance.mode = SessionMode.signedOut;
    });
    var path = '';
    final service = AgentQuotaService(
      clientFactory: () => MockClient((request) async {
        path = request.url.path;
        expect(request.method, 'POST');
        expect(request.headers['Authorization'], 'Bearer $token');
        return http.Response(jsonEncode({'user_name': 'Candy'}), 200);
      }),
    );
    await service.syncUserName();
    expect(path, '/api/agent-quota/sync-name');
  });

  testWidgets('warning dialog is compact and has one confirmation action', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AgentQuotaWarningDialog(
                  message: agentQuotaExhausted,
                  exhausted: true,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Agent 額度不足'), findsOneWidget);
    expect(find.text('確定'), findsOneWidget);
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Material && widget.type == MaterialType.card,
              ),
            ),
          )
          .width,
      lessThanOrEqualTo(336),
    );
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  test('compact token formatting at K and M boundaries', () {
    expect(formatAgentTokens(0), '0');
    expect(formatAgentTokens(25), '<0.1K');
    expect(formatAgentTokens(500), '0.5K');
    expect(formatAgentTokens(100000), '100K');
    expect(formatAgentTokens(12500), '12.5K');
    expect(formatAgentTokens(999999), '1M');
    expect(formatAgentTokens(1200000), '1.2M');
  });

  testWidgets('quota details, refresh and permanent code redemption', (
    tester,
  ) async {
    final service = FakeQuotaService();
    await tester.pumpWidget(
      MaterialApp(home: AgentQuotaPage(service: service)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Agent額度'), findsOneWidget);
    expect(find.text('92%'), findsOneWidget);
    expect(find.textContaining('137.5K'), findsNothing);
    expect(find.text('每日 00:00 補充額度'), findsOneWidget);
    expect(find.textContaining('補充 40K'), findsNothing);
    expect(find.textContaining('150K'), findsNothing);
    expect(tester.widget<Text>(find.text('92%')).style?.fontSize, 44);
    expect(tester.widget<Text>(find.text('剩餘額度')).style?.fontSize, 14);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .minHeight,
      12,
    );
    expect(find.byType(SystemInputField), findsOneWidget);
    expect(find.text('12.5K token'), findsOneWidget);
    expect(find.text('配對阿月'), findsOneWidget);
    expect(find.text('阿月悄悄話'), findsOneWidget);
    expect(find.text('語音阿月'), findsOneWidget);
    service.quota = {
      ...service.quota,
      'remaining_percent': 0,
      'remaining_tokens': 0,
    };
    service.changed();
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Sunnyfan116');
    await tester.ensureVisible(find.text('兌換'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('兌換'));
    await tester.pumpAndSettle();
    expect(service.enteredCode, 'Sunnyfan116');
    expect(find.text('無限'), findsOneWidget);
    expect(find.text('12.5K token'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('session change clears the visible quota before new load', (
    tester,
  ) async {
    final service = _GateQuotaService();
    final session = AppSession.instance;
    session.user = {'\$id': 'quota-owner'};
    session.mode = SessionMode.online;
    addTearDown(() {
      session.user = null;
      session.mode = SessionMode.signedOut;
    });
    await tester.pumpWidget(
      MaterialApp(home: AgentQuotaPage(service: service)),
    );
    await tester.pumpAndSettle();
    expect(find.text('92%'), findsOneWidget);

    service.blockLoad = true;
    service.loadGate = Completer<Map<String, dynamic>>();
    session.user = {'\$id': 'different-owner'};
    session.notifyListeners();
    await tester.pump();
    expect(find.text('92%'), findsNothing);
    service.loadGate!.complete(service.quota);
    await tester.pumpAndSettle();
  });

  testWidgets('redeem clears a superseded refresh spinner', (tester) async {
    final service = _GateQuotaService();
    final session = AppSession.instance;
    session.user = {'\$id': 'quota-owner'};
    session.mode = SessionMode.online;
    addTearDown(() {
      session.user = null;
      session.mode = SessionMode.signedOut;
    });
    await tester.pumpWidget(
      MaterialApp(home: AgentQuotaPage(service: service)),
    );
    await tester.pumpAndSettle();
    service.blockLoad = true;
    service.loadGate = Completer<Map<String, dynamic>>();
    service.changed();
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'RACE-CODE');
    await tester.ensureVisible(find.text('兌換'));
    await tester.pump();
    await tester.tap(find.text('兌換'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    service.loadGate!.complete(service.quota);
    await tester.pumpAndSettle();
  });

  test('error inspection preserves original body and HTTP status', () async {
    final service = RecordingQuotaService();
    final body = jsonEncode({
      'detail': {
        'code': 'agent_quota_exhausted',
        'message': agentQuotaExhausted,
      },
    });
    final response = http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      403,
    );
    final result = await service.inspect(response);
    expect(service.warning, agentQuotaExhausted);
    expect(result.statusCode, 403);
    expect(await result.stream.bytesToString(), body);
  });

  testWidgets('compact layout does not overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AgentQuotaPage(service: FakeQuotaService())),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('兌換'));
    expect(tester.takeException(), isNull);
  });
}
