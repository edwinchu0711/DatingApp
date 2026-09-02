import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('找阿月入口恢復仍存在的上次房間並以 legacy 房降級', () {
    final source = File('lib/pages/matching_page.dart').readAsStringSync();
    final methodStart = source.indexOf('Future<void> _openAiChat()');
    final nextMethod = source.indexOf('Route<T> _dreamRoute', methodStart);

    expect(methodStart, isNonNegative);
    expect(nextMethod, greaterThan(methodStart));

    final method = source.substring(methodStart, nextMethod);
    expect(method, contains("prefs.getString('last_ai_room_\${user.\$id}')"));
    expect(method, contains('AiRoomCacheService().load(user.\$id)'));
    expect(method, contains('if (!stillExists) lastRoomId = null'));
    expect(method, contains('MatchChatPage(aiRoomId: roomId)'));
  });
}
