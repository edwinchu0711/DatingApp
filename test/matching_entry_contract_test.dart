import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('找阿月立即恢復上次房間，伺服器確認刪除後才降級', () {
    final source = File('lib/pages/matching_page.dart').readAsStringSync();
    final methodStart = source.indexOf('Future<void> _openAiChat()');
    final nextMethod = source.indexOf('Route<T> _dreamRoute', methodStart);
    final method = source.substring(methodStart, nextMethod);
    expect(method, contains('AppSession.instance.userId'));
    expect(method, contains("prefs.getString('last_ai_room_\$userId')"));
    expect(method, isNot(contains('getCurrentUser()')));
    expect(method, isNot(contains('AiRoomCacheService().load')));
    expect(method, contains('_openingAiChat'));
    final chat = File('lib/pages/match_chat_page.dart').readAsStringSync();
    expect(chat, contains('e.statusCode == 404'));
    expect(chat, contains('const MatchChatPage()'));
  });
}
