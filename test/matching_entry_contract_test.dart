import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('找阿月配對入口固定開啟完整功能的 legacy 房', () {
    final source = File('lib/pages/matching_page.dart').readAsStringSync();
    final methodStart = source.indexOf('Future<void> _openAiChat()');
    final nextMethod = source.indexOf('Route<T> _dreamRoute', methodStart);

    expect(methodStart, isNonNegative);
    expect(nextMethod, greaterThan(methodStart));

    final method = source.substring(methodStart, nextMethod);
    expect(method, contains('const MatchChatPage()'));
    expect(method, isNot(contains('aiRoomId:')));
    expect(method, isNot(contains('last_ai_room_')));
    expect(method, isNot(contains('listAiRooms')));
  });
}
