import 'dart:io';

import 'package:dating_app/pages/match_chat_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('topic room restores and displays its assessment status', () {
    final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
    final initializeStart = source.indexOf(
      'Future<void> _initializeAiRoom(String userId)',
    );
    final initializeEnd = source.indexOf(
      'Future<void> _loadAiRooms()',
      initializeStart,
    );
    final menuStart = source.indexOf(
      'Widget _buildRoomSheetTile(Map<String, dynamic> room)',
    );
    final menuEnd = source.indexOf(
      'Future<void> _createAndOpenRoom()',
      menuStart,
    );

    final initialize = source.substring(initializeStart, initializeEnd);
    final menu = source.substring(menuStart, menuEnd);
    expect(initialize, contains("json['assessment_state']"));
    expect(initialize, contains("json['assessment_kind']"));
    expect(menu, contains('_roomAssessmentStatus(room)'));
    expect(menu, contains('深層探索'));
    expect(menu, contains('進行中'));
    expect(menu, contains('等待確認'));
  });

  test('optimistic public message includes selected mention labels', () {
    final displayed = composeMentionedMessageText(
      text: '我想知道這個人的喜好',
      mentionedIds: const ['contact-1'],
      contacts: const [
        {'id': 'contact-1', 'name': '小安'},
      ],
    );

    expect(displayed, '@小安 我想知道這個人的喜好');
  });

  test('proposal revision accepts server numeric and string values', () {
    expect(parseProposalRevision(3), 3);
    expect(parseProposalRevision(4.0), 4);
    expect(parseProposalRevision('5'), 5);
    expect(parseProposalRevision(null), isNull);
  });

  test(
    'proposal cards use nested canonical match id and show decline reasons',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      expect(source, contains('final cardMatchId = _matchIdFromMetadata('));
      expect(source, contains('已送出要記錄的婉拒原因'));
      expect(source, contains('未記錄偏好'));
      expect(source, contains('雙方都已接受，配對成功！'));
    },
  );

  test('private final reply replaces the pending placeholder', () {
    final source = File(
      'lib/pages/mediator_private_chat_page.dart',
    ).readAsStringSync();
    expect(source, contains('_messages[pendingIndex].isPending'));
    expect(source, contains('_messages[pendingIndex] = _PrivateChatEntry('));
  });
}
