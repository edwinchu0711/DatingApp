import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:dating_app/services/app_session.dart';

class PendingClient extends http.BaseClient {
  final response = Completer<http.StreamedResponse>();
  int calls = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    calls++;
    return response.future;
  }
}

void main() {
  setUp(() {
    AppSession.instance.user = {'\$id': 'test-user'};
    AppSession.instance.mode = SessionMode.online;
  });
  tearDown(() {
    AppSession.instance.user = null;
    AppSession.instance.mode = SessionMode.signedOut;
  });
  test('closing a page does not mark the whole app offline', () async {
    final inner = PendingClient();
    final client = SessionHttpClient(inner);
    final pending = client.get(Uri.parse('https://example.test/read'));
    final error = expectLater(pending, throwsA(isA<http.ClientException>()));
    client.close();
    inner.response.completeError(http.ClientException('client closed'));
    await error;
    expect(AppSession.instance.mode, SessionMode.online);
  });
  test('transport failures enable read-only mode and block writes', () async {
    final inner = PendingClient();
    final client = SessionHttpClient(inner);
    final pending = client.get(Uri.parse('https://example.test/read'));
    final error = expectLater(pending, throwsA(isA<http.ClientException>()));
    inner.response.completeError(http.ClientException('network unavailable'));
    await error;
    expect(AppSession.instance.readOnly, isTrue);
    await expectLater(
      client.post(Uri.parse('https://example.test/write')),
      throwsStateError,
    );
    expect(inner.calls, 1);
  });
  test('business errors do not mark a working connection offline', () async {
    final inner = PendingClient();
    final client = SessionHttpClient(inner);
    inner.response.complete(http.StreamedResponse(const Stream.empty(), 409));
    expect(
      (await client.get(Uri.parse('https://example.test/read'))).statusCode,
      409,
    );
    expect(AppSession.instance.mode, SessionMode.online);
  });
}
