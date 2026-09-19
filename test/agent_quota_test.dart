import 'package:dating_app/widgets/agent_quota_warning_dialog.dart';
import 'package:dating_app/widgets/custom_widgets/glass_widgets.dart';
import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/appwrite_jwt_provider.dart';
import 'package:http/testing.dart';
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
  Future<Map<String, dynamic>> load() async => Map.of(quota);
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

void main() {
  test(
    'every authenticated login rechecks quota even for the same account',
    () async {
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
      expect(calls, 2);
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
    expect(find.text('每日午夜 00:00 更新'), findsOneWidget);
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
