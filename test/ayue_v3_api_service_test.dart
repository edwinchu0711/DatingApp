import 'dart:convert';

import 'package:dating_app/services/app_session.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AyueV3ApiService ownerService(http.Client client, String owner) {
  final previousUser = AppSession.instance.user,
      previousMode = AppSession.instance.mode;
  AppSession.instance.user = {r'$id': owner};
  AppSession.instance.mode = SessionMode.online;
  AppSession.instance.epoch++;
  addTearDown(() {
    AppSession.instance.user = previousUser;
    AppSession.instance.mode = previousMode;
    AppSession.instance.epoch++;
  });
  return AyueV3ApiService(
    client: client,
    agentJwtProvider: () async => 'test-owner-jwt',
  );
}

void main() {
  group('AyueNdjsonDecoder', () {
    test('reconstructs UTF-8 NDJSON split at every byte boundary', () {
      final bytes = utf8.encode(
        '${jsonEncode({'type': 'run_started', 'agent_run_id': 'opaque'})}\n'
        '${jsonEncode({'type': 'stage', 'text': '阿月正在確認你的行事曆…'})}\n'
        '${jsonEncode({'type': 'tool_started', 'text': '阿月確認中…'})}\n'
        '${jsonEncode({'type': 'token', 'text': '哈'})}\n'
        '${jsonEncode({'type': 'token', 'text': '囉'})}\n'
        '${jsonEncode({
          'type': 'final',
          'response': {'reply': '好了'},
        })}\n',
      );

      for (var split = 0; split <= bytes.length; split++) {
        final decoder = AyueNdjsonDecoder();
        final events = <AyueV3StreamEvent>[
          ...decoder.add(bytes.sublist(0, split)),
          ...decoder.add(bytes.sublist(split)),
          ...decoder.close(),
        ];
        expect(events.map((event) => event.type), [
          'run_started',
          'stage',
          'tool_started',
          'token',
          'token',
          'final',
        ]);
        expect(events[1].text, '阿月正在確認你的行事曆…');
        expect(events[2].text, '阿月確認中…');
        expect(events[3].text, '哈');
        expect(events[4].text, '囉');
        expect(events.last.response?.messages, ['好了']);
      }
    });

    test('rejects missing terminal and data after terminal', () {
      final noTerminal = AyueNdjsonDecoder()
        ..add(utf8.encode('{"type":"run_started"}\n'));
      expect(noTerminal.close, throwsFormatException);

      final afterTerminal = AyueNdjsonDecoder();
      expect(
        () => afterTerminal.add(
          utf8.encode(
            '{"type":"final","response":{"reply":"ok"}}\n'
            '{"type":"tool_started","text":"late"}\n',
          ),
        ),
        throwsFormatException,
      );
    });
  });

  test(
    'final response accepts additive fields and typed presentation data',
    () {
      final response = AyueV3FinalResponse.fromJson({
        'reply': 'fallback',
        'messages': ['第一段', '第二段'],
        'presentation_blocks': [
          {'type': 'notice', 'title': '確認'},
        ],
        'place_cards': [
          {'name': '咖啡店'},
        ],
        'sources': [
          {'title': '來源', 'url': 'https://example.com'},
        ],
        'calendar_state_changed': true,
        'match_state_changed': true,
        'future_additive_field': {'safe': true},
      });

      expect(response.messages, ['第一段', '第二段']);
      expect(response.presentationBlocks.single['type'], 'notice');
      expect(response.placeCards.single['name'], '咖啡店');
      expect(response.calendarStateChanged, isTrue);
      expect(response.matchStateChanged, isTrue);
    },
  );

  test('match search and proactive result parse additive lifecycle fields', () {
    final search = AyueMatchSearchState.fromJson({
      'status': 'running',
      'step': 'matchmaker_request',
      'progress_percent': 65,
      'cancellable': true,
    });
    final proactive = ProactiveCheckResponse.fromJson({
      'has_new': true,
      'type': 'match_proposal',
      'message': '找到人選',
      'proposal_room_id': 'ai_room::owner::proposal::match-1',
      'origin_room_id': 'ai_room::owner::origin',
    });

    expect(search.isRunning, isTrue);
    expect(search.cancellable, isTrue);
    expect(proactive.proposalRoomId, contains('proposal'));
    expect(proactive.originRoomId, 'ai_room::owner::origin');
  });

  test('proactive result parses a safe source entry for the original room', () {
    final proactive = ProactiveCheckResponse.fromJson({
      'has_new': true,
      'type': 'match_proposal',
      'message': '已整理好邀請',
      'origin_room_id': 'ai_room::owner::match_hub',
      'source_room_id': 'ai_room::owner::origin',
      'source_entry': {
        'room_id': 'ai_room::owner::origin',
        'message_id': 'system-event:source-entry',
        'sender_id': 'untrusted-value',
        'content': '我找到一位可以介紹給你的人，介紹放在阿月牽線。',
        'message_type': 'text',
        'metadata': {
          'event_type': 'match_proposal_ready',
          'destination_room_id': 'ai_room::owner::match_hub',
          'focus_match_id': 'match-1',
          'proposal_namespace': 'relationship_match',
          'match_id': 'match-1',
          'private_user_id': 'must-not-leak',
        },
      },
    });

    final entry = proactive.sourceEntry;
    expect(entry, isNotNull);
    expect(entry!.roomId, 'ai_room::owner::origin');
    expect(entry.messageId, 'system-event:source-entry');
    expect(entry.content, contains('介紹放在阿月牽線'));
    expect(entry.senderId, 'ai_assistant');
    expect(entry['destination_room_id'], isNull);
    expect(entry.metadata['destination_room_id'], 'ai_room::owner::match_hub');
    expect(entry.metadata['focus_match_id'], 'match-1');
    expect(entry.metadata.containsKey('private_user_id'), isFalse);
  });

  test('source entry is ignored without a stable id or room', () {
    expect(
      parseSafeProactiveSourceEntry({
        'content': '沒有可安全合併的訊息',
        'message_type': 'text',
      }),
      isNull,
    );
    expect(
      parseSafeProactiveSourceEntry({
        'room_id': 'room',
        'message_id': 'id',
        'content': '   ',
      }),
      isNull,
    );
  });

  test(
    'match decision sends CAS fields and exposes bounded 409 state',
    () async {
      late Map<String, dynamic> sent;
      final client = MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'detail': {
                'message': '配對狀態已變更',
                'current_status': 'accepted',
                'current_revision': 4,
              },
            }),
          ),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );

      try {
        await service.decideMatch(
          userId: 'user-1',
          matchId: 'opaque-match',
          action: 'accept',
          expectedStatus: 'pending',
          expectedRevision: 3,
        );
        fail('Expected a stale match decision.');
      } on AyueV3ApiException catch (error) {
        expect(error.isStaleMatchDecision, isTrue);
        expect(error.currentStatus, 'accepted');
        expect(error.currentRevision, 4);
      }
      expect(sent['expected_status'], 'pending');
      expect(sent['expected_revision'], 3);
      expect(sent['action'], 'accept');
    },
  );

  test('match search requires confirmation by default', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({'status': 'queued'}), 200);
    });
    final service = ownerService(client, 'user-1');

    final status = await service.requestMatchSearch(userId: 'user-1');
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/match/request');
    expect(status, 'queued');
    expect(sent['confirmed'], isFalse);
    expect(sent['force_new'], isTrue);
    expect(sent['source'], 'explicit_next');
  });

  test(
    'match search sends confirmation only when explicitly requested',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'status': 'queued'}), 200);
      });
      final service = ownerService(client, 'user-1');

      final status = await service.requestMatchSearch(
        userId: 'user-1',
        confirmed: true,
      );
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/match/request');
      expect(status, 'queued');
      expect(sent['confirmed'], isTrue);
      expect(sent['force_new'], isTrue);
      expect(sent['source'], 'explicit_next');
    },
  );

  test('private Ayue keeps an isolated V2 streaming endpoint', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response.bytes(
        utf8.encode(
          '${jsonEncode({'type': 'run_started', 'agent_run_id': 'private-run'})}\n'
          '${jsonEncode({
            'type': 'final',
            'response': {'reply': '悄悄回覆'},
          })}\n',
        ),
        200,
        headers: {'content-type': 'application/x-ndjson; charset=utf-8'},
      );
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );

    final events = await service
        .streamPrivateMessage(
          userId: 'user-1',
          otherId: 'user-2',
          message: '只在這裡說',
        )
        .toList();
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/mediator/private/stream');
    expect(sent['other_id'], 'user-2');
    expect(events.last.response?.reply, '悄悄回覆');
  });

  test(
    'profile location reads bootstrap and updates the coarse fields',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'user_location': {
                  'country': '台灣',
                  'city': '高雄市',
                  'district': '鹽埕區',
                  'display_name': '高雄市鹽埕區',
                },
              }),
            ),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'status': 'success',
              'location': {
                'country': '台灣',
                'city': '台北市',
                'district': '中山區',
                'display_name': '台北市中山區',
              },
            }),
          ),
          200,
        );
      });
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );

      final existing = await service.getProfileLocation('user-1');
      expect(requests.first.url.path, '/api/init');
      expect(requests.first.url.queryParameters['user_id'], 'user-1');
      expect(existing.city, '高雄市');
      expect(existing.district, '鹽埕區');

      final updated = await service.updateProfileLocation(
        userId: 'user-1',
        city: '台北市',
        district: '中山區',
      );
      final sent = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(requests.last.method, 'PATCH');
      expect(requests.last.url.path, '/api/profile/location');
      expect(sent, {'user_id': 'user-1', 'city': '台北市', 'district': '中山區'});
      expect(updated.displayName, '台北市中山區');
    },
  );

  test('profile edits are mirrored to the Mongo profile endpoint', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response.bytes(utf8.encode('{"status":"success"}'), 200);
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );

    await service.syncProfileToMongo(
      userId: 'user-1',
      data: {
        'name': '新名字',
        'phone': '0912345678',
        'age': 28,
        'region': '高雄市',
        'photo_id': 'photo-1',
        'userinfo': '喜歡散步',
      },
    );

    expect(captured.method, 'PATCH');
    expect(captured.url.path, '/api/profile');
    expect(jsonDecode(captured.body), {
      'user_id': 'user-1',
      'name': '新名字',
      'phone': '0912345678',
      'age': 28,
      'region': '高雄市',
      'photo_id': 'photo-1',
      'userinfo': '喜歡散步',
    });
  });

  test('place autocomplete stays on the server-owned endpoint', () async {
    late http.Request sent;
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        sent = request;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'suggestions': [
                {
                  'provider': 'google',
                  'place_id': 'ChIJplace',
                  'name': '台北車站',
                  'address': '台北市中正區',
                  'description': '台北車站，台北市中正區',
                },
              ],
            }),
          ),
          200,
        );
      }),
    );

    final suggestions = await service.autocompletePlaces(input: '台北車');

    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/places/autocomplete');
    expect(jsonDecode(sent.body), {'input': '台北車'});
    expect(suggestions.single['name'], '台北車站');
  });

  test('calendar cancel echoes the server revision', () async {
    late Map<String, dynamic> sent;
    final client = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'event': {
              'event_id': 'event-1',
              'status': 'cancelled',
              'revision': 8,
            },
          }),
        ),
        200,
      );
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );
    const event = AyueCalendarEvent(
      eventId: 'event-1',
      sourceType: 'personal',
      status: 'confirmed',
      title: '晚餐',
      startAt: null,
      endAt: null,
      timezone: 'Asia/Taipei',
      location: '',
      notes: '',
      revision: 7,
    );

    final cancelled = await service.cancelCalendarEvent(
      userId: 'user-1',
      event: event,
    );

    expect(sent['expected_revision'], 7);
    expect(cancelled.status, 'cancelled');
    expect(cancelled.revision, 8);
  });

  test('shared date reschedule uses the canonical calendar routes', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      final withdrawing = request.url.path.endsWith('/reschedule/cancel');
      return http.Response(
        jsonEncode({
          'event': {
            'event_id': 'date-event-1',
            'source_type': 'date',
            'status': withdrawing ? 'confirmed' : 'pending_reconfirmation',
            'revision': withdrawing ? 5 : 4,
          },
        }),
        200,
      );
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );
    const event = AyueCalendarEvent(
      eventId: 'date-event-1',
      sourceType: 'date',
      status: 'confirmed',
      title: '共同晚餐',
      startAt: null,
      endAt: null,
      timezone: 'Asia/Taipei',
      location: '原地點',
      notes: '原備註',
      activity: '吃晚餐',
      budget: '每人 500',
      revision: 3,
    );

    final proposed = await service.rescheduleCalendarEvent(
      userId: 'user-1',
      event: event,
      date: '2026-08-30',
      startTime: '18:30',
      endTime: '20:00',
      location: '新地點',
      notes: '新備註',
    );
    final proposalBody =
        jsonDecode(requests.first.body) as Map<String, dynamic>;
    expect(
      requests.first.url.path,
      '/api/calendar/events/date-event-1/reschedule',
    );
    expect(proposalBody['activity'], '吃晚餐');
    expect(proposalBody['expected_revision'], 3);
    expect(proposalBody['budget'], '每人 500');
    expect(proposalBody['date'], '2026-08-30');
    expect(proposed.status, 'pending_reconfirmation');

    await service.cancelCalendarReschedule(
      userId: 'user-1',
      event: const AyueCalendarEvent(
        eventId: 'date-event-1',
        sourceType: 'date',
        status: 'pending_reconfirmation',
        title: '共同晚餐',
        startAt: null,
        endAt: null,
        timezone: 'Asia/Taipei',
        location: '',
        notes: '',
        revision: 4,
      ),
    );
    final withdrawalBody =
        jsonDecode(requests.last.body) as Map<String, dynamic>;
    expect(
      requests.last.url.path,
      '/api/calendar/events/date-event-1/reschedule/cancel',
    );
    expect(withdrawalBody['expected_revision'], 4);
  });

  test(
    'relationship invite response stays scoped to the accepted pair',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'coordination': {'status': 'active', 'revision': 2},
          }),
          200,
        );
      });
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );

      await service.respondToRelationshipDateInvite(
        userId: 'user-1',
        otherId: 'user-2',
        coordinationId: 'date-card-1',
        accepted: true,
      );
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/relationship/date/invite/respond');
      expect(sent['user_id'], 'user-1');
      expect(sent['other_id'], 'user-2');
      expect(sent['coordination_id'], 'date-card-1');
      expect(sent['accepted'], isTrue);
    },
  );

  test('public history preserves typed assessment state', () async {
    final client = MockClient((request) async {
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'messages': [
              {'sender_id': 'owner', 'content': '嗨'},
            ],
            'assessment_state': 'active',
            'assessment_kind': 'deep_profile',
            'assessment_revision': 5,
          }),
        ),
        200,
      );
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );

    final state = await service.getPublicConversationState('owner');

    expect(state.messages.single['content'], '嗨');
    expect(state.assessmentState, 'active');
    expect(state.assessmentKind, 'deep_profile');
    expect(state.assessmentRevision, 5);
  });

  test('recent context polling echoes only the opaque run key', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'current_context': '最近在準備考試',
            'revision': 3,
            'process': {'state': 'completed', 'outcome': 'updated'},
          }),
        ),
        200,
      );
    });
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      client: client,
    );

    final state = await service.getRecentContextStatus(
      userId: 'owner',
      runKey: '0123456789abcdef0123456789abcdef',
    );

    expect(captured.url.path, '/api/profile/recent-context/status');
    expect(
      captured.url.queryParameters['run_key'],
      '0123456789abcdef0123456789abcdef',
    );
    expect(state.processState, 'completed');
    expect(state.revision, 3);
  });

  test(
    'public mention and typed assessment cancel share one stream send',
    () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {'reply': '已退出', 'assessment_state': 'cancelled'},
            })}\n',
          ),
          200,
        );
      });
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );

      await service
          .streamPublicMessage(
            userId: 'owner',
            message: '退出測驗',
            mentionedOtherIds: const ['accepted-contact'],
            assessmentAction: 'cancel',
          )
          .toList();
      final sent = jsonDecode(captured.body) as Map<String, dynamic>;

      expect(captured.url.path, '/api/direct_chat/stream');
      expect(captured.headers['X-Ayue-Stream-Tokens'], 'v1');
      expect(sent['mentioned_other_ids'], ['accepted-contact']);
      expect(sent['mentions_inline'], isFalse);
      expect(sent['assessment_action'], 'cancel');
    },
  );

  test('agent streams attach a best-effort Appwrite owner JWT', () async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    late http.Request captured;
    final service = AyueV3ApiService(
      agentJwtProvider: () async => 'appwrite-owner-jwt',
      client: MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {'reply': '完成'},
            })}\n',
          ),
          200,
        );
      }),
    );

    await service
        .streamPublicMessage(userId: 'owner', message: '我今天有什麼行程？')
        .toList();

    expect(captured.headers['Authorization'], 'Bearer appwrite-owner-jwt');
  });

  test(
    'relationship memories are owner-authenticated and person scoped',
    () async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      late http.Request captured;
      final service = AyueV3ApiService(
        agentJwtProvider: () async => 'owner-jwt',
        client: MockClient((request) async {
          captured = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'memories': [
                  {
                    'memory_id': 'memory-1',
                    'other_user_id': 'other',
                    'other_display_name': '小明',
                    'topic': '聊天感受',
                    'statement': '我覺得聊天偏冷淡、我覺得對方外表很帥',
                    'schema_version': 2,
                    'facets': [
                      {
                        'facet_id': 'facet-1',
                        'text': '我覺得聊天偏冷淡',
                        'updated_at': 900,
                      },
                      {
                        'facet_id': 'facet-2',
                        'text': '我覺得對方外表很帥',
                        'updated_at': 1000,
                      },
                    ],
                    'version': 2,
                    'updated_at': 1000,
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );

      final memories = await service.getRelationshipMemories(
        'owner',
        otherUserId: 'other',
      );

      expect(captured.headers['Authorization'], 'Bearer owner-jwt');
      expect(captured.url.queryParameters['other_id'], 'other');
      expect(memories.single.statement, '我覺得聊天偏冷淡、我覺得對方外表很帥');
      expect(memories.single.schemaVersion, 2);
      expect(memories.single.facets.map((facet) => facet.facetId), [
        'facet-1',
        'facet-2',
      ]);
      expect(memories.single.version, 2);
    },
  );

  test(
    'single relationship facet update sends facet id and CAS version',
    () async {
      final previousUser = AppSession.instance.user;
      final previousMode = AppSession.instance.mode;
      AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
      AppSession.instance.mode = SessionMode.online;
      addTearDown(() {
        AppSession.instance.user = previousUser;
        AppSession.instance.mode = previousMode;
      });
      late Map<String, dynamic> capturedBody;
      final service = AyueV3ApiService(
        agentJwtProvider: () async => 'owner-jwt',
        client: MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'memory': {
                  'memory_id': 'memory-1',
                  'other_user_id': 'other',
                  'other_display_name': '小明',
                  'topic': '相處感受',
                  'statement': '我覺得對方見面時很熱情',
                  'schema_version': 2,
                  'facets': [
                    {
                      'facet_id': 'facet-1',
                      'text': '我覺得對方見面時很熱情',
                      'updated_at': 1100,
                    },
                  ],
                  'version': 3,
                  'updated_at': 1100,
                },
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final updated = await service.updateRelationshipMemory(
        userId: 'owner',
        memoryId: 'memory-1',
        expectedVersion: 2,
        facetId: 'facet-1',
        statement: '我覺得對方見面時很熱情',
      );

      expect(capturedBody['facet_id'], 'facet-1');
      expect(capturedBody['expected_version'], 2);
      expect(updated.facets.single.text, '我覺得對方見面時很熱情');
    },
  );

  test('agent JWT is never sent to a non-production origin', () async {
    final previousUser = AppSession.instance.user;
    final previousMode = AppSession.instance.mode;
    AppSession.instance.user = <String, dynamic>{r'$id': 'owner'};
    AppSession.instance.mode = SessionMode.online;
    addTearDown(() {
      AppSession.instance.user = previousUser;
      AppSession.instance.mode = previousMode;
    });
    var jwtCalls = 0;
    late http.Request captured;
    final service = AyueV3ApiService(
      baseUrl: 'http://example.test',
      agentJwtProvider: () async {
        jwtCalls++;
        return 'must-not-leak';
      },
      client: MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          utf8.encode(
            '${jsonEncode({
              'type': 'final',
              'response': {'reply': '完成'},
            })}\n',
          ),
          200,
        );
      }),
    );

    await service.streamPublicMessage(userId: 'owner', message: '測試').toList();

    expect(jwtCalls, 0);
    expect(captured.headers.containsKey('Authorization'), isFalse);
  });

  test('memory disable uses the server key and narrow action', () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({'status': 'success'}), 200);
    });
    final service = ownerService(client, 'owner');

    await service.disableProfileMemory(userId: 'owner', key: 'memory-key');
    final sent = jsonDecode(captured.body) as Map<String, dynamic>;

    expect(captured.url.path, '/api/profile/memories/action');
    expect(sent, {
      'user_id': 'owner',
      'key': 'memory-key',
      'action': 'disable',
    });
  });

  group('AyueMatchProposalProjection', () {
    test('prefers the canonical V4 viewer reason', () {
      final metadata = <String, dynamic>{
        'match_id': 'match-v4',
        'matches': [
          {
            'match_id': 'match-v4',
            'viewer_reason': '等等，我想到一位值得認識看看的人 👀',
            'recommendation_reason': '舊版發起人理由',
            'receiver_reason': '舊版接收者理由',
          },
        ],
      };

      expect(AyueMatchProposalProjection.matchId(metadata), 'match-v4');
      expect(
        AyueMatchProposalProjection.reason(
          metadata,
          isReceiver: false,
          fallbackText: '通用提示',
        ),
        '等等，我想到一位值得認識看看的人 👀',
      );
    });

    test('maps canonical terminal states to non-actionable labels', () {
      expect(AyueMatchProposalProjection.isTerminal('accepted'), isTrue);
      expect(AyueMatchProposalProjection.isTerminal('pending'), isFalse);
      expect(
        AyueMatchProposalProjection.terminalLabel('accepted'),
        '雙方都已接受，聊天室已開啟。',
      );
    });
  });
}
