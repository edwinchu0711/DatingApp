import 'dart:convert';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/widgets/decline_reason_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> openFeedback(
  WidgetTester tester,
  List<String> reasons,
  void Function(List<String>?) complete,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => complete(
              await showDeclineReasonDialog(context, reasons: reasons),
            ),
            child: const Text('婉拒'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('婉拒'));
  await tester.pumpAndSettle();
}

void main() {
  test('canonical options work without the legacy matches list', () {
    expect(
      AyueMatchProposalProjection.declineReasons({
        'match_id': 'proposal',
        'decline_reason_options': ['夜生活', '音樂祭'],
      }),
      ['夜生活', '音樂祭'],
    );
  });

  test('nested canonical options and legacy tags are both supported', () {
    expect(
      AyueMatchProposalProjection.declineReasons({
        'matches': [
          {
            'decline_reason_options': ['重視自由'],
          },
        ],
      }),
      ['重視自由'],
    );
    expect(
      AyueMatchProposalProjection.declineReasons({
        'matches': [
          {
            'distinctive_tags': ['近期情境：音樂祭', '興趣：爬山'],
          },
        ],
      }),
      ['近期情境：音樂祭', '興趣：爬山'],
    );
    expect(
      AyueMatchProposalProjection.declineReasons({'other_context': '平常愛爬山'}),
      ['平常愛爬山'],
    );
  });

  test('explicit empty options do not revive stale legacy preferences', () {
    expect(
      AyueMatchProposalProjection.declineReasons({
        'decline_reason_options': <String>[],
        'matches': [
          {
            'distinctive_tags': ['舊的選項'],
          },
        ],
      }),
      isEmpty,
    );
  });

  test('malformed options are not stringified into selectable traits', () {
    expect(
      AyueMatchProposalProjection.declineReasons({
        'decline_reason_options': [
          null,
          {'private': 'data'},
          7,
          '',
          '音樂祭',
          '音樂祭',
        ],
      }),
      ['音樂祭'],
    );
  });

  test('hydration preserves options with the existing revision guard', () {
    final metadata = <String, dynamic>{'match_id': 'p', 'proposal_revision': 2};
    final merged = AyueMatchProposalProjection.mergeState(metadata, {
      'match_id': 'p',
      'status': 'pending',
      'proposal_revision': 3,
      'decline_reason_options': ['比較外向'],
    });
    expect(AyueMatchProposalProjection.declineReasons(merged), ['比較外向']);
    final stale = AyueMatchProposalProjection.mergeState(merged, {
      'match_id': 'p',
      'status': 'draft',
      'proposal_revision': 2,
      'decline_reason_options': ['舊的選項'],
    });
    expect(AyueMatchProposalProjection.declineReasons(stale), ['比較外向']);
    final cleared = AyueMatchProposalProjection.mergeState(merged, {
      'match_id': 'p',
      'status': 'pending',
      'proposal_revision': 3,
      'decline_reason_options': <String>[],
    });
    expect(AyueMatchProposalProjection.declineReasons(cleared), isEmpty);
  });

  testWidgets(
    'remembering requires a selection; explicit opt-out returns no reasons',
    (tester) async {
      List<String>? result;
      await openFeedback(tester, ['個性：外向'], (value) => result = value);
      final button = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, '記錄原因並婉拒'),
      );
      expect(button.onPressed, isNull);
      await tester.tap(find.text('外向'));
      await tester.pump();
      await tester.tap(find.text('只婉拒，不記錄'));
      await tester.pumpAndSettle();
      expect(result, isEmpty);
    },
  );

  testWidgets(
    'remember returns every selected original option without category filters',
    (tester) async {
      const reasons = ['個性：外向', '近期情境：看音樂祭', '興趣：爬山', '價值觀：自由', '未來規劃：旅行'];
      List<String>? result;
      await openFeedback(tester, reasons, (value) => result = value);
      for (final label in ['外向', '看音樂祭', '爬山', '自由', '旅行']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pump();
      }
      await tester.tap(find.text('記錄原因並婉拒'));
      await tester.pumpAndSettle();
      expect(result, reasons);
    },
  );

  testWidgets('cancel does not submit either a decision or preferences', (
    tester,
  ) async {
    var completed = false;
    List<String>? result = ['not-returned-yet'];
    await openFeedback(tester, ['外向'], (value) {
      completed = true;
      result = value;
    });
    await tester.tap(find.text('外向'));
    await tester.tap(find.text('先不拒絕'));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(result, isNull);
  });

  testWidgets(
    'missing options still allow a decline without invented dislikes',
    (tester) async {
      List<String>? result;
      await openFeedback(tester, [], (value) => result = value);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text('這張提案沒有可勾選的原因，你仍可只婉拒、不記錄。'), findsOneWidget);
      await tester.tap(find.text('只婉拒，不記錄'));
      await tester.pumpAndSettle();
      expect(result, isEmpty);
    },
  );

  test(
    'decision HTTP payload forwards selected reasons unchanged for both namespaces',
    () async {
      const selected = ['個性：外向', '近期情境：看音樂祭'];
      final bodies = <Map<String, dynamic>>[];
      final api = AyueV3ApiService(
        baseUrl: 'https://service.misproject.us.ci',
        client: MockClient((request) async {
          expect(request.url.path, '/api/match/decision');
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({'status': 'success', 'new_status': 'declined'}),
            200,
          );
        }),
      );
      addTearDown(api.dispose);
      for (final namespace in ['relationship_match', 'event_invitation']) {
        await api.decideMatch(
          userId: 'owner',
          matchId: 'proposal',
          action: 'decline',
          expectedStatus: 'draft',
          expectedRevision: 2,
          proposalNamespace: namespace,
          explicitReasons: selected,
        );
      }
      expect(
        bodies.map((body) => body['explicit_reasons']),
        everyElement(selected),
      );
      expect(bodies.map((body) => body['expected_revision']), everyElement(2));
    },
  );
}
