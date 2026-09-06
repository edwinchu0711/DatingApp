import 'dart:convert';
import 'dart:io';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AyueV3ApiService fakeApi(http.Response Function(http.Request) respond) {
  final client = MockClient((request) async => respond(request));
  addTearDown(client.close);
  return AyueV3ApiService(
    baseUrl: 'https://service.misproject.us.ci',
    client: client,
  );
}

http.Response jsonResponse(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

AyueMatchDecisionResult decision(
  String state, {
  String otherId = '',
  String status = 'success',
}) => AyueMatchDecisionResult(
  status: status,
  newStatus: state,
  otherId: otherId,
  otherName: '',
);

void main() {
  test(
    'decision sends namespace and parses accepted target, revision and room reuse',
    () async {
      final api = fakeApi((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/match/decision');
        final body = jsonDecode(request.body) as Map;
        expect(body['proposal_namespace'], 'event_invitation');
        expect(body['expected_status'], 'pending');
        expect(body['expected_revision'], 1);
        return jsonResponse({
          'status': 'success',
          'new_status': 'accepted',
          'other_id': 'alice',
          'proposal_revision': 2,
          'proposal_namespace': 'event_invitation',
          'chat_reused': true,
        });
      });
      final result = await api.decideMatch(
        userId: 'bob',
        matchId: 'proposal',
        action: 'accept',
        expectedStatus: 'pending',
        expectedRevision: 1,
        proposalNamespace: 'event_invitation',
      );
      expect(result.isAccepted, isTrue);
      expect(result.otherId, 'alice');
      expect(result.revision, 2);
      expect(result.proposalNamespace, 'event_invitation');
      expect(result.chatReused, isTrue);
    },
  );

  test('legacy callers may still omit the optional namespace', () async {
    final api = fakeApi((request) {
      expect(jsonDecode(request.body), isNot(contains('proposal_namespace')));
      return jsonResponse({'status': 'success', 'new_status': 'pending'});
    });
    final result = await api.decideMatch(
      userId: 'alice',
      matchId: 'proposal',
      action: 'accept',
      expectedStatus: 'draft',
    );
    expect(result.chatReused, isFalse);
    expect(result.proposalNamespace, isEmpty);
  });

  test(
    'accepted response target opens without waiting for another state read',
    () async {
      var reads = 0;
      final api = fakeApi((_) {
        reads++;
        return jsonResponse({});
      });
      expect(
        await api.resolveAcceptedChatTarget(
          userId: 'bob',
          matchId: 'proposal',
          decision: decision('accepted', otherId: 'alice'),
        ),
        'alice',
      );
      expect(reads, 0);
    },
  );

  test(
    'waiting, declined and failed decisions never resolve a chat target',
    () async {
      var reads = 0;
      final api = fakeApi((_) {
        reads++;
        return jsonResponse({'status': 'accepted', 'other_id': 'must-not-use'});
      });
      for (final result in [
        decision('pending', otherId: 'must-not-use'),
        decision('declined', otherId: 'must-not-use'),
        decision('accepted', otherId: 'must-not-use', status: 'error'),
      ]) {
        expect(
          await api.resolveAcceptedChatTarget(
            userId: 'bob',
            matchId: 'proposal',
            decision: result,
          ),
          isEmpty,
        );
      }
      expect(reads, 0);
    },
  );

  test(
    'missing post-accept target is recovered with one read, never another write',
    () async {
      final methods = <String>[];
      final api = fakeApi((request) {
        methods.add(request.method);
        expect(request.url.path, '/api/match/state');
        expect(request.url.queryParameters, {
          'user_id': 'bob',
          'match_id': 'proposal',
        });
        return jsonResponse({
          'status': 'accepted',
          'other_id': 'alice',
          'chat_reused': true,
        });
      });
      expect(
        await api.resolveAcceptedChatTarget(
          userId: 'bob',
          matchId: 'proposal',
          decision: decision('accepted'),
        ),
        'alice',
      );
      expect(methods, ['GET']);
    },
  );

  test(
    'fallback must confirm accepted state before using any identity',
    () async {
      final api = fakeApi(
        (_) => jsonResponse({'status': 'pending', 'other_id': 'must-not-use'}),
      );
      expect(
        await api.resolveAcceptedChatTarget(
          userId: 'bob',
          matchId: 'proposal',
          decision: decision('accepted'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'failed navigation read does not change or retry committed acceptance',
    () async {
      var reads = 0;
      final api = fakeApi((request) {
        expect(request.method, 'GET');
        reads++;
        return jsonResponse({'detail': 'temporarily unavailable'}, 503);
      });
      final accepted = decision('accepted');
      expect(
        await api.resolveAcceptedChatTarget(
          userId: 'bob',
          matchId: 'proposal',
          decision: accepted,
        ),
        isEmpty,
      );
      expect(reads, 1);
      expect(accepted.isAccepted, isTrue);
    },
  );

  test(
    'nested event cards and historical cards are recognized without relabeling relationship cards',
    () {
      final nested = <String, dynamic>{
        'matches': [
          {
            'match_id': 'proposal',
            'proposal_namespace': 'event_invitation',
            'event': {'title': '港邊市集'},
          },
        ],
      };
      expect(
        AyueMatchProposalProjection.namespaceOf(nested),
        'event_invitation',
      );
      expect(AyueMatchProposalProjection.eventFrom(nested)?['title'], '港邊市集');
      expect(AyueMatchProposalProjection.isEventInvitation(nested), isTrue);
      expect(
        AyueMatchProposalProjection.isEventInvitation({
          'event': {'title': '市集'},
        }),
        isTrue,
      );
      expect(
        AyueMatchProposalProjection.isEventInvitation({
          ...nested,
          'proposal_namespace': 'relationship_match',
        }),
        isFalse,
      );
      expect(
        AyueMatchProposalProjection.namespaceOf({'match_id': 'legacy'}),
        isNull,
      );
    },
  );

  test(
    'hydration retains event details, namespace and accepted room reuse',
    () {
      final original = <String, dynamic>{
        'match_id': 'proposal',
        'canonical_status': 'pending',
        'proposal_revision': 1,
        'matches': [
          {
            'event': {'title': '舊的公開標題'},
          },
        ],
      };
      final hydrated = AyueMatchProposalProjection.mergeState(original, {
        'match_id': 'proposal',
        'status': 'accepted',
        'stage': 'completed',
        'proposal_revision': 2,
        'proposal_namespace': 'event_invitation',
        'chat_reused': true,
        'event': {'title': '港邊市集', 'time_precision': 'date'},
      });
      expect(AyueMatchProposalProjection.eventFrom(hydrated)?['title'], '港邊市集');
      expect(
        AyueMatchProposalProjection.namespaceOf(hydrated),
        'event_invitation',
      );
      expect(hydrated['chat_reused'], isTrue);
      expect(
        AyueMatchProposalProjection.terminalLabel('accepted', chatReused: true),
        '雙方都已接受，沿用既有聊天室。',
      );
      expect(original['canonical_status'], 'pending');
      expect(
        AyueMatchProposalProjection.eventFrom(original)?['title'],
        '舊的公開標題',
      );

      final refreshed = AyueMatchProposalProjection.mergeState(hydrated, {
        'match_id': 'proposal',
        'status': 'accepted',
        'proposal_revision': 2,
      });
      expect(
        AyueMatchProposalProjection.eventFrom(refreshed)?['title'],
        '港邊市集',
      );
      expect(refreshed['chat_reused'], isTrue);
    },
  );

  test(
    'late polling cannot revive an ended event invitation or replace its newer details',
    () {
      final ended = <String, dynamic>{
        'match_id': 'proposal',
        'canonical_status': 'declined',
        'proposal_revision': 3,
        'proposal_namespace': 'event_invitation',
        'event': {'title': '保留的活動'},
      };
      for (final revision in [2, 4]) {
        expect(
          AyueMatchProposalProjection.mergeState(ended, {
            'match_id': 'proposal',
            'status': 'pending',
            'proposal_revision': revision,
            'event': {'title': '不該覆寫'},
          }),
          same(ended),
        );
      }
    },
  );

  test(
    'chat page wires event details, namespace and explicit post-consent navigation',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      expect(source, contains('EventProposalDetails('));
      expect(source, contains("isEvent ? '活動牽線提案' : '阿月牽線提案'"));
      expect(source, isNot(contains('final candidateId =')));
      expect(source, contains('counterpartyNickname:'));
      expect(
        source,
        contains(
          'proposalNamespace: AyueMatchProposalProjection.namespaceOf(metadata)',
        ),
      );
      expect(source, contains("'accepted_chat_cta': true"));
      expect(source, contains('_openAcceptedChatFromMetadata('));
      expect(source, contains("if (accepted && currentStatus == 'accepted')"));
      expect(
        source,
        contains('event: AyueMatchProposalProjection.eventFrom(state)'),
      );
    },
  );
}
