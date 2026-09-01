import 'package:dating_app/pages/chat_room_page.dart';
import 'package:dating_app/services/chat_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage notice(BlockedNoticePerspective perspective) {
  return ChatMessage(
    id: 'notice-${perspective.name}',
    senderId: 'ai_assistant',
    receiverId: 'owner',
    roomId: 'other_owner',
    content: 'server copy',
    timestamp: DateTime(2026, 9, 1, 12, 34),
    messageType: 'system',
    metadata: const <String, dynamic>{'event_type': 'blocked_notice'},
    blockedNoticePerspective: perspective,
  );
}

void main() {
  testWidgets('blocked sender notice is centered with sender-specific copy', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlockedSystemNotice(
            message: notice(BlockedNoticePerspective.sender),
          ),
        ),
      ),
    );

    expect(
      find.descendant(
        of: find.byType(BlockedSystemNotice),
        matching: find.byType(Center),
      ),
      findsWidgets,
    );
    expect(find.text(kBlockedNoticeSenderText), findsOneWidget);
    expect(find.text(kBlockedNoticeReceiverText), findsNothing);
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    final text = tester.widget<Text>(find.text(kBlockedNoticeSenderText));
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
  });

  test('receiver and legacy notices choose safe copy', () {
    expect(
      blockedNoticeTextFor(notice(BlockedNoticePerspective.receiver)),
      kBlockedNoticeReceiverText,
    );
    expect(
      blockedNoticeTextFor(notice(BlockedNoticePerspective.unknown)),
      kBlockedNoticeUnknownText,
    );
  });
}
