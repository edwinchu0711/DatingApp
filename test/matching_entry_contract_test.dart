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

  test('多 AI 房間會持續同步配對進度與持久化提案入口', () {
    final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
    final initStart = source.indexOf('Future<void> _initializeAiRoom');
    final initEnd = source.indexOf('Future<void> _loadAiRooms', initStart);
    final initMethod = source.substring(initStart, initEnd);
    final finalStateStart = source.indexOf('void _applyFinalState');
    final finalStateEnd = source.indexOf(
      'Future<void> _loadMentionContacts',
      finalStateStart,
    );
    final finalState = source.substring(finalStateStart, finalStateEnd);

    expect(initMethod, contains('_startProactivePolling()'));
    expect(initMethod, contains('_refreshMatchStatus()'));
    expect(finalState, contains('response.matchStateChanged'));
    expect(finalState, contains('_refreshMatchStatus()'));
    expect(source, contains("'match_proposal_ready'"));
    expect(source, contains("const Text('查看這張邀請')"));
    for (final step in <String>[
      'candidate_qualification',
      'matchmaker_request',
      'matchmaker_response',
      'proposal_write',
    ]) {
      expect(source, contains("'$step'"));
    }
  });
}
