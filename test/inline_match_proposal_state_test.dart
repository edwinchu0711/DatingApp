import 'dart:io';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> card(String id, int revision) => {
  'event_type': 'match_proposal',
  'match_id': id,
  'canonical_status': 'pending',
  'stage': 'waiting_other',
  'proposal_revision': revision,
};

void main() {
  test('text confirmation result merges into the original proposal card', () {
    final original = card('proposal', 2);
    final updated = AyueMatchProposalProjection.mergeState(original, {
      'match_id': 'proposal',
      'status': 'declined',
      'stage': 'declined',
      'proposal_revision': 3,
      'decision_action': 'cancel',
    });
    expect(updated['canonical_status'], 'declined');
    expect(
      AyueMatchProposalProjection.isTerminal(updated['canonical_status']),
      isTrue,
    );
    expect(
      AyueMatchProposalProjection.terminalLabel(
        'declined',
        decisionAction: updated['decision_action'],
      ),
      '這張提案已撤回。',
    );
    expect(original['canonical_status'], 'pending');
  });

  test(
    'late polling cannot revive an ended card or overwrite a newer revision',
    () {
      final ended = {
        ...card('proposal', 3),
        'canonical_status': 'declined',
        'decision_action': 'cancel',
      };
      expect(
        AyueMatchProposalProjection.mergeState(ended, {
          'match_id': 'proposal',
          'status': 'pending',
          'stage': 'waiting_other',
          'proposal_revision': 2,
        }),
        same(ended),
      );
      expect(
        AyueMatchProposalProjection.mergeState(ended, {
          'match_id': 'another-proposal',
          'status': 'accepted',
          'proposal_revision': 9,
        }),
        same(ended),
      );
      expect(
        AyueMatchProposalProjection.mergeState(ended, {
          'match_id': 'proposal',
          'status': 'draft',
          'proposal_revision': 4,
        }),
        same(ended),
      );
    },
  );

  test(
    'pending confirmation does not change a proposal; unavailable cards disable actions',
    () {
      final original = card('proposal', 2);
      final response = AyueV3FinalResponse.fromJson({
        'reply': '要撤回嗎？',
        'match_state_changed': false,
      });
      expect(response.matchStateChanged, isFalse);
      expect(
        AyueMatchProposalProjection.isTerminal(original['canonical_status']),
        isFalse,
      );
      expect(AyueMatchProposalProjection.isTerminal('unavailable'), isTrue);
    },
  );

  test('inline delivery has origin and card metadata but no separate room', () {
    final result = ProactiveCheckResponse.fromJson({
      'has_new': true,
      'type': 'match_proposal',
      'message': '提案來了',
      'surface': 'global_mediator',
      'origin_room_id': 'origin',
      'metadata': {
        ...card('proposal', 0),
        'canonical_status': 'draft',
        'stage': 'waiting_user',
      },
    });
    expect(result.originRoomId, 'origin');
    expect(result.proposalRoomId, isEmpty);
    expect(AyueMatchProposalProjection.matchId(result.metadata), 'proposal');
  });

  test(
    'public room refreshes cards after text actions, polling and initialization',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      final finalState = source.substring(
        source.indexOf('void _applyFinalState('),
        source.indexOf('Future<void> _loadMentionContacts'),
      );
      expect(finalState, contains('response.matchStateChanged'));
      expect(finalState, contains('_hydrateProposalCards()'));
      final poll = source.substring(
        source.indexOf('Future<void> _checkProactiveMessage()'),
        source.indexOf('bool _isMatchProposalResponse('),
      );
      expect(poll, contains('_hydrateProposalCards()'));
      expect(
        poll.indexOf('response.originRoomId != currentRoomId'),
        lessThan(poll.indexOf('_isMatchProposalResponse(response)')),
      );
      expect(poll, isNot(contains('_openProposalRoom(')));
      final initialize = source.substring(
        source.indexOf('Future<void> _initializeAiRoom'),
        source.indexOf('Future<void> _loadAiRooms'),
      );
      expect(initialize, contains('_hydrateProposalCards()'));
      expect(source, contains('generation != _proposalHydrationGeneration'));
    },
  );

  test(
    'Hub-origin proactive results merge their original-room source entry',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      final pollStart = source.indexOf('Future<void> _checkProactiveMessage()');
      final pollEnd = source.indexOf(
        'bool _sourceEntryIsNavigationPointer',
        pollStart,
      );
      final poll = source.substring(pollStart, pollEnd);
      expect(poll, contains('response.sourceEntry'));
      expect(poll, contains('_mergeProactiveSourceEntry'));
      expect(poll, contains('hubOrigin && sourceEntryMerged'));
      expect(
        poll.indexOf('_mergeProactiveSourceEntry'),
        lessThan(poll.indexOf('response.originRoomId != currentRoomId')),
      );
      expect(source, contains('_deduplicateChatEntries'));
      expect(source, contains('_localProactiveSourceEntryKey'));
    },
  );
}
