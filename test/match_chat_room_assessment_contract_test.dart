import 'dart:io';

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
}
