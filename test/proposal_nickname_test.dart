import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String reason(Map<String, dynamic> metadata, {bool receiver = false}) =>
    AyueMatchProposalProjection.reason(
      metadata,
      isReceiver: receiver,
      fallbackText: '原本的理由',
    );

void main() {
  test(
    'normal and event proposal reasons include the verified public nickname',
    () {
      for (final namespace in ['relationship_match', 'event_invitation']) {
        final metadata = <String, dynamic>{
          'counterparty_nickname': '小晴',
          'viewer_reason': '你們都喜歡看電影。',
          'proposal_namespace': namespace,
        };
        expect(reason(metadata), '這次的牽線對象是「小晴」。\n你們都喜歡看電影。');
        expect(reason(metadata, receiver: true), reason(metadata));
        expect(metadata['viewer_reason'], '你們都喜歡看電影。');
      }
    },
  );

  test(
    'legacy nested cards keep their role-specific reason and public nickname',
    () {
      final metadata = <String, dynamic>{
        'matches': [
          {
            'counterparty_nickname': '小葵',
            'recommendation_reason': '給發起人的理由',
            'receiver_reason': '給接收人的理由',
          },
        ],
      };
      expect(reason(metadata), contains('「小葵」。\n給發起人的理由'));
      expect(reason(metadata, receiver: true), contains('「小葵」。\n給接收人的理由'));
    },
  );

  test(
    'missing nickname never falls back to raw IDs or unverified candidate names',
    () {
      final metadata = <String, dynamic>{
        'other_id': 'private-account-id',
        'matches': [
          {
            'matched_user_id': 'another-private-id',
            'matched_user_name': '不可信的名字',
          },
        ],
      };
      expect(reason(metadata), '原本的理由');
      expect(AyueMatchProposalProjection.nicknameOf(metadata), isEmpty);
    },
  );

  test(
    'an explicit empty or malformed nickname clears older nested labels',
    () {
      for (final value in [
        '',
        null,
        12,
        {'name': 'invalid'},
      ]) {
        final metadata = <String, dynamic>{
          'counterparty_nickname': value,
          'matches': [
            {'counterparty_nickname': '舊名字'},
          ],
        };
        expect(reason(metadata), '原本的理由');
      }
    },
  );

  test(
    'same-revision hydration can refresh a name without accepting stale state',
    () {
      final metadata = <String, dynamic>{
        'match_id': 'proposal',
        'proposal_revision': 2,
        'canonical_status': 'pending',
        'counterparty_nickname': '舊暱稱',
      };
      final fresh = AyueMatchProposalProjection.mergeState(metadata, {
        'match_id': 'proposal',
        'proposal_revision': 2,
        'status': 'pending',
        'counterparty_nickname': '新暱稱',
      });
      expect(AyueMatchProposalProjection.nicknameOf(fresh), '新暱稱');
      final stale = AyueMatchProposalProjection.mergeState(fresh, {
        'match_id': 'proposal',
        'proposal_revision': 1,
        'status': 'draft',
        'counterparty_nickname': '更舊的名字',
      });
      expect(AyueMatchProposalProjection.nicknameOf(stale), '新暱稱');
    },
  );

  test(
    'history retains names after decisions but unavailable cards hide them',
    () {
      for (final status in ['accepted', 'declined', 'expired']) {
        final metadata = <String, dynamic>{
          'canonical_status': status,
          'counterparty_nickname': '小葵',
        };
        expect(reason(metadata), contains('「小葵」'));
      }
      expect(
        reason({
          'canonical_status': 'unavailable',
          'counterparty_nickname': '不可保留',
        }),
        '原本的理由',
      );
    },
  );

  test(
    'nickname rendering is bounded and does not duplicate its own introduction',
    () {
      expect(
        AyueMatchProposalProjection.nicknameOf({
          'counterparty_nickname': '晴' * 80,
        }),
        '晴' * 30,
      );
      final metadata = <String, dynamic>{
        'counterparty_nickname': '小葵',
        'viewer_reason': '這次的牽線對象是「小葵」。\n原本的理由',
      };
      expect(reason(metadata), metadata['viewer_reason']);
    },
  );

  test('nickname is never turned into an optional decline reason', () {
    expect(
      AyueMatchProposalProjection.declineReasons({
        'counterparty_nickname': '小葵',
        'decline_reason_options': ['喜歡爬山'],
      }),
      ['喜歡爬山'],
    );
  });

  testWidgets('reason text renders the public nickname literally', (
    tester,
  ) async {
    final text = reason({
      'counterparty_nickname': '小葵 [A]',
      'viewer_reason': '你們都有共同興趣。',
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Text(text))));
    expect(find.text('這次的牽線對象是「小葵 [A]」。\n你們都有共同興趣。'), findsOneWidget);
  });
}
