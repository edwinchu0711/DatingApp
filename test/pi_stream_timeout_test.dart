import 'dart:async';
import 'dart:convert';

import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _DelayedClient extends http.BaseClient {
  final Duration delay;
  final Stream<List<int>> Function()? body;
  int calls = 0;
  _DelayedClient(this.delay, {this.body});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    await Future<void>.delayed(delay);
    return http.StreamedResponse(
      body?.call() ??
          Stream.value(
            utf8.encode(
              '${jsonEncode({
                'type': 'final',
                'response': {'reply': '搜尋已準備，請確認。'},
              })}\n',
            ),
          ),
      200,
    );
  }
}

void main() {
  test(
    'public response after twenty seconds is received without resending',
    () {
      fakeAsync((time) {
        final client = _DelayedClient(const Duration(seconds: 20));
        final service = AyueV3ApiService(
          baseUrl: 'http://example.test',
          client: client,
        );
        final events = <AyueV3StreamEvent>[];
        Object? error;
        service
            .streamPublicMessage(userId: 'owner', message: '找衝浪人選')
            .listen(events.add, onError: (Object e) => error = e);
        time.flushMicrotasks();
        time.elapse(const Duration(seconds: 16));
        expect(error, isNull);
        time.elapse(const Duration(seconds: 5));
        expect(events.single.response?.reply, '搜尋已準備，請確認。');
        expect(client.calls, 1);
      });
    },
  );

  test('connect timeout is localized and never claims server cancellation', () {
    fakeAsync((time) {
      final client = _DelayedClient(const Duration(seconds: 60));
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );
      Object? error;
      service
          .streamPublicMessage(
            userId: 'owner',
            message: '',
            choiceId: 'choice',
            choiceAction: 'confirm',
          )
          .listen((_) {}, onError: (Object e) => error = e);
      time.flushMicrotasks();
      time.elapse(const Duration(seconds: 31));
      expect(error, isA<AyueV3ApiException>());
      expect(error.toString(), contains('可能仍在處理'));
      expect(error.toString(), isNot(contains('TimeoutException')));
      expect(error.toString(), isNot(contains('已停止')));
      expect(client.calls, 1);
      time.elapse(const Duration(seconds: 30));
      expect(client.calls, 1);
    });
  });

  test('blank keepalives do not extend the overall response deadline', () {
    fakeAsync((time) {
      final controller = StreamController<List<int>>();
      final client = _DelayedClient(
        Duration.zero,
        body: () => controller.stream,
      );
      final service = AyueV3ApiService(
        baseUrl: 'http://example.test',
        client: client,
      );
      Object? error;
      service
          .streamPublicMessage(userId: 'owner', message: '找人')
          .listen((_) {}, onError: (Object e) => error = e);
      time.flushMicrotasks();
      time.elapse(Duration.zero);
      time.flushMicrotasks();
      expect(controller.hasListener, isTrue);
      for (var i = 0; i < 14; i++) {
        controller.add(utf8.encode('\n'));
        time.elapse(const Duration(seconds: 10));
      }
      expect(error, isNull);
      time.elapse(const Duration(seconds: 11));
      expect(error, isA<AyueV3ApiException>());
      expect(client.calls, 1);
      controller.close();
      time.flushMicrotasks();
    });
  });
}
