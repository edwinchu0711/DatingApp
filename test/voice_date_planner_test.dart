import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dating_app/services/app_voice/voice_date_planner.dart';
import 'package:dating_app/services/app_voice/voice_latency.dart';
import 'package:dating_app/services/app_voice/app_voice_ayue_result.dart';
import 'package:dating_app/services/app_voice/app_voice_models.dart';
import 'package:dating_app/widgets/voice_date_plan_cards.dart';
import 'package:flutter/material.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final request = <String, dynamic>{
    'city': '台北',
    'date': '2030-10-12',
    'start_time': '18:00',
    'budget': 500,
    'contact_name': '小安',
  };
  final now = DateTime(2030, 10, 10);
  const calendar = AppVoiceActionResult.success(
    '沒有行程',
    data: {'events': [], 'complete': true},
  );
  const places = AppVoiceActionResult.success(
    '查到地點',
    data: {
      'recommendations': [
        {'name': '咖啡A', 'address_summary': '台北市A路'},
        {'name': '咖啡B', 'address_summary': '台北市B路'},
      ],
    },
  );
  VoiceDatePlanner planner({
    VoicePlanRead? read,
    VoicePlanRead? search,
    bool Function()? current,
    DateTime Function()? clock,
    Future<List<Map<String, String>>> Function()? memory,
  }) => VoiceDatePlanner(
    calendar: read ?? (_) async => calendar,
    places: search ?? (_) async => places,
    memories:
        memory ??
        () async => [
          {'label': '安靜', 'stance': 'like'},
        ],
    isCurrent: current ?? () => true,
    now: clock ?? () => now,
  );

  test('asks only missing details without calling services', () async {
    var calls = 0;
    final p = planner(
      search: (_) async {
        calls++;
        return places;
      },
    );
    final first = await p.run('a', {'city': '台北'}, memoryAllowed: true);
    expect(first.status, 'needs_input');
    expect(first.message, '想安排在哪一天？');
    final next = await p.run('a', {'date': '2030-10-12'}, memoryAllowed: true);
    expect(next.message, '大約幾點開始？');
    expect(calls, 0);
  });
  test(
    'options use actual places and disclose unknown costs without writing',
    () async {
      final result = await planner().run('a', request, memoryAllowed: true);
      final options = (result.data['date_plan'] as Map)['options'] as List;
      expect(options, hasLength(2));
      expect(options.first['title'], '咖啡A');
      expect(options.first['cost'], contains('實際價格待確認'));
      expect(options.first['preferences'], [
        {'label': '安靜', 'stance': 'like'},
      ]);
      expect(options.first['calendar_draft']['end_time'], '19:30');
      final select = await planner().run('a', {
        'operation': 'select',
        'plan_ref': options.first['plan_ref'],
      }, memoryAllowed: true);
      expect(select.message, contains('尚未傳送或加入行事曆'));
      final other = await planner().run('b', {
        'operation': 'select',
        'plan_ref': options.first['plan_ref'],
      }, memoryAllowed: true);
      expect(other.errorCode, 'stale_target');
      final expired =
          await planner(clock: () => now.add(const Duration(minutes: 31))).run(
            'a',
            {'operation': 'select', 'plan_ref': options.first['plan_ref']},
            memoryAllowed: true,
          );
      expect(expired.errorCode, 'stale_target');
    },
  );
  test(
    'one-time ignore and revoked permission never read or adopt preferences',
    () async {
      var reads = 0;
      final p = planner(
        memory: () async {
          reads++;
          return [
            {'label': '每人預算300元', 'stance': 'require'},
          ];
        },
        search: (values) async {
          expect(values['preferences'], isEmpty);
          expect(values['budget'], isNull);
          return places;
        },
      );
      await p.run('a', {
        ...request,
        'ignore_preferences': true,
        'ignore_budget': true,
      }, memoryAllowed: true);
      expect(reads, 0);
      await p.run('b', {
        ...request,
        'ignore_budget': true,
      }, memoryAllowed: false);
      expect(reads, 0);
    },
  );
  test(
    'calendar conflict is surfaced; incomplete reads cannot claim free time',
    () async {
      final busy = await planner(
        read: (_) async => const AppVoiceActionResult.success(
          '忙碌',
          data: {
            'complete': true,
            'events': [
              {
                'date': '2030-10-12',
                'start_time': '18:30',
                'end_time': '20:00',
              },
            ],
          },
        ),
      ).run('a', request, memoryAllowed: false);
      expect(busy.message, contains('重疊'));
      final unknown = await planner(
        read: (_) async => const AppVoiceActionResult.failure('網路中斷'),
      ).run('b', request, memoryAllowed: false);
      expect(unknown.message, contains('尚無法確認'));
    },
  );
  test('quota failure stops place model call', () async {
    var called = false;
    final r = await planner(
      read: (_) async => const AppVoiceActionResult.failure(
        '額度用完',
        errorCode: 'agent_quota_exhausted',
      ),
      search: (_) async {
        called = true;
        return places;
      },
    ).run('a', request, memoryAllowed: false);
    expect(r.errorCode, 'agent_quota_exhausted');
    expect(called, isFalse);
  });
  test('late older planning response cannot replace a newer plan', () async {
    final gate = Completer<AppVoiceActionResult>();
    final entered = Completer<void>();
    final old = planner(
      search: (_) {
        entered.complete();
        return gate.future;
      },
    ).run('a', request, memoryAllowed: false);
    await entered.future;
    final fresh = await planner().run('a', {
      ...request,
      'city': '台中',
    }, memoryAllowed: false);
    gate.complete(places);
    expect((await old).success, isFalse);
    final options = (fresh.data['date_plan'] as Map)['options'] as List;
    expect(
      (await planner().run('a', {
        'operation': 'select',
        'plan_ref': options.first['plan_ref'],
      }, memoryAllowed: false)).success,
      isTrue,
    );
  });
  test('latency records one sample per turn without content', () {
    final m = VoiceLatency();
    expect(m.firstAudio(), isNull);
    m.speechEnded();
    expect(m.firstAudio(), isNonNegative);
    expect(m.firstAudio(), isNull);
    m.speechStarted();
    m.speechEnded();
    expect(m.firstAudio(), isNonNegative);
    m.actionStarted('a');
    expect(m.actionFinished('a'), isNonNegative);
    expect(m.actionFinished('a'), isNull);
  });
  test(
    'verified place facts preserve sources while rejecting unsafe links',
    () {
      final result = voicePlaceRecommendations([
        {
          'name': '咖啡A',
          'provider': 'google',
          'map_url': 'javascript:alert(1)',
          'price_range': {
            'start_price': {'currency_code': 'TWD', 'units': 250},
            'end_price': {'currency_code': 'TWD', 'units': 400},
          },
          'opening_hours': {
            'weekday_descriptions': ['星期六 10:00–20:00'],
          },
          'walking_duration_seconds': 650,
        },
      ]).single;
      expect(result['price_min_twd'], '250');
      expect(result['price_summary'], contains('400'));
      expect(result['hours_summary'], contains('當日例外待確認'));
      expect(result['walking_summary'], contains('11 分鐘'));
      expect(result.containsKey('map_url'), isFalse);
    },
  );
  test(
    'known over-budget venues are omitted but unknown price stays explicit',
    () async {
      final result = await planner(
        search: (_) async => const AppVoiceActionResult.success(
          '查到地點',
          data: {
            'recommendations': [
              {'name': '昂貴餐廳', 'price_min_twd': '900'},
              {'name': '價格未提供的咖啡廳'},
            ],
          },
        ),
      ).run('a', request, memoryAllowed: false);
      final options = (result.data['date_plan'] as Map)['options'] as List;
      expect(options, hasLength(1));
      expect(options.single['title'], '價格未提供的咖啡廳');
      expect(options.single['cost'], contains('待確認'));
    },
  );
  test(
    'withdrawing memory permission cannot expose a cached preference',
    () async {
      final built = await planner().run('a', request, memoryAllowed: true);
      final options = (built.data['date_plan'] as Map)['options'] as List;
      final selected = await planner().run('a', {
        'operation': 'select',
        'plan_ref': options.first['plan_ref'],
      }, memoryAllowed: false);
      expect(selected.errorCode, 'permission_denied');
      expect(selected.data, isEmpty);
    },
  );
  testWidgets(
    'comparison cards fit narrow screens and select only an opaque reference',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VoiceDatePlanCards(
                options: [
                  {
                    'plan_ref': 'plan-one',
                    'title': '咖啡A',
                    'cost': '價格待確認',
                    'availability': '沒有時段衝突',
                    'preferences': [
                      {'label': '安靜', 'stance': 'like'},
                    ],
                  },
                ],
                onSelect: (ref) => selected = ref,
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('採用的長期偏好'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('voice_plan_select_0')));
      expect(selected, 'plan-one');
      expect(tester.takeException(), isNull);
    },
  );
}
