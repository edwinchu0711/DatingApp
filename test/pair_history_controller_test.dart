import 'dart:async';
import 'dart:convert';

import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/pair_history_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> row(
  String id,
  num timestamp, {
  String? text,
  Map<String, dynamic>? metadata,
}) => {
  'message_id': id,
  'sender_id': 'other',
  'room_id': 'other_owner',
  'timestamp': timestamp,
  'content': text ?? id,
  'message_type': metadata == null ? 'text' : 'mediator_card',
  'metadata': ?metadata,
};
http.Response response(
  List<Map<String, dynamic>> rows, {
  bool more = false,
  num? cursor,
  String? cursorId,
  Object? canonical,
}) => http.Response(
  jsonEncode({
    'messages': rows,
    'has_more': more,
    'next_before': cursor,
    'next_before_id': cursorId,
    'date_coordination': canonical,
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test(
    'older pages round-trip precise opaque cursor and retain timestamp ties',
    () async {
      var calls = 0;
      final service = ChatService(
        client: MockClient((request) async {
          final query = request.url.queryParameters;
          if (calls++ == 0) {
            expect(query['limit'], '2');
            return response(
              [row('c', 1720000000.123456), row('d', 1720000000.123456)],
              more: true,
              cursor: 1720000000.123456,
              cursorId: 'opaque:c',
            );
          }
          expect(query['before'], '1720000000.123456');
          expect(query['before_id'], 'opaque:c');
          expect(query.containsKey('through'), isFalse);
          return response(
            [row('a', 1720000000.123456), row('b', 1720000000.123456)],
            cursor: 1720000000.123456,
            cursorId: 'opaque:a',
          );
        }),
      );
      final history = PairHistoryController(
        service: service,
        owner: 'owner',
        contact: 'other',
        pageSize: 2,
      );
      await history.refresh();
      expect((await history.loadOlder()).map((m) => m.id), [
        'd',
        'c',
        'b',
        'a',
      ]);
      expect(history.hasMore, isFalse);
      service.dispose();
    },
  );

  test(
    'through sync retains burst arrivals and removes deleted rows while updating metadata',
    () async {
      var calls = 0;
      final service = ChatService(
        client: MockClient((request) async {
          if (calls++ == 0) {
            return response(
              [row('old', 1), row('deleted', 2)],
              more: true,
              cursor: 1,
              cursorId: 'opaque:old',
            );
          }
          expect(request.url.queryParameters['through'], '1');
          expect(request.url.queryParameters['through_id'], 'opaque:old');
          expect(request.url.queryParameters.containsKey('limit'), isFalse);
          return response(
            [
              row(
                'old',
                1,
                text: 'updated',
                metadata: {
                  'risk': {'level': 'restricted'},
                },
              ),
              ...List.generate(60, (index) => row('new-$index', index + 3)),
            ],
            more: true,
            cursor: 1,
            cursorId: 'opaque:old',
          );
        }),
      );
      final history = PairHistoryController(
        service: service,
        owner: 'owner',
        contact: 'other',
      );
      await history.refresh();
      final messages = await history.refresh();
      expect(messages, hasLength(61));
      expect(messages.any((message) => message.id == 'deleted'), isFalse);
      expect(messages.last.content, 'updated');
      expect(messages.last.riskLevel, 'restricted');
      service.dispose();
    },
  );

  test(
    'empty authoritative window preserves cursor to reach older surviving messages',
    () async {
      var calls = 0;
      final service = ChatService(
        client: MockClient((request) async {
          if (calls++ == 0) {
            return response(
              [row('removed', 10)],
              more: true,
              cursor: 10,
              cursorId: 'opaque:removed',
            );
          }
          if (calls == 2) return response([], more: true);
          expect(request.url.queryParameters['before_id'], 'opaque:removed');
          return response(
            [row('survivor', 1)],
            cursor: 1,
            cursorId: 'opaque:survivor',
          );
        }),
      );
      final history = PairHistoryController(
        service: service,
        owner: 'owner',
        contact: 'other',
      );
      await history.refresh();
      expect(await history.refresh(), isEmpty);
      expect(history.hasMore, isTrue);
      expect((await history.loadOlder()).single.id, 'survivor');
      service.dispose();
    },
  );

  test(
    'paging reprojects old and current date cards against canonical latest state',
    () async {
      var calls = 0;
      final service = ChatService(
        client: MockClient((_) async {
          if (calls++ == 0) {
            return response(
              [
                row(
                  'new-card',
                  10,
                  metadata: {
                    'event_type': 'date_coordination_form',
                    'coordination_id': 'date',
                    'status': 'active',
                    'revision': 1,
                  },
                ),
              ],
              more: true,
              cursor: 10,
              cursorId: 'new-cursor',
              canonical: {
                'coordination_id': 'date',
                'status': 'active',
                'revision': 1,
              },
            );
          }
          return response(
            [
              row(
                'old-card',
                1,
                metadata: {
                  'event_type': 'date_coordination_invite',
                  'coordination_id': 'date',
                  'status': 'pending_partner',
                },
              ),
            ],
            cursor: 1,
            cursorId: 'old-cursor',
            canonical: {
              'coordination_id': 'date',
              'status': 'completed',
              'revision': 2,
            },
          );
        }),
      );
      final history = PairHistoryController(
        service: service,
        owner: 'owner',
        contact: 'other',
      );
      await history.refresh();
      final messages = await history.loadOlder();
      expect(messages.first.metadata['status'], 'completed');
      expect(messages.first.metadata['revision'], 2);
      expect(messages.last.metadata['status'], 'expired');
      service.dispose();
    },
  );

  test(
    'refresh and paging share one in-flight operation without losing a boundary',
    () async {
      var calls = 0;
      final gate = Completer<http.Response>();
      final service = ChatService(
        client: MockClient((_) {
          calls++;
          return gate.future;
        }),
      );
      final history = PairHistoryController(
        service: service,
        owner: 'owner',
        contact: 'other',
      );
      final first = history.refresh();
      final second = history.loadOlder();
      final third = history.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      gate.complete(
        response(
          [row('one', 1)],
          more: true,
          cursor: 1,
          cursorId: 'one-cursor',
        ),
      );
      await Future.wait([first, second, third]);
      expect(history.boundary?.id, 'one-cursor');
      service.dispose();
    },
  );

  test(
    'legacy history remains unbounded and normalized independent of response order',
    () async {
      final service = ChatService(
        client: MockClient((request) async {
          expect(request.url.queryParameters.containsKey('limit'), isFalse);
          return response([row('second', 2), row('first', 1), row('third', 3)]);
        }),
      );
      expect(
        (await service.getMessages(
          currentUserId: 'owner',
          contactId: 'other',
        )).map((message) => message.id),
        ['third', 'second', 'first'],
      );
      service.dispose();
    },
  );
}
