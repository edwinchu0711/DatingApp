import 'package:dating_app/services/chat_service.dart';
import 'package:dating_app/services/receiver_intervention_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage intervention(
  String id,
  DateTime timestamp, {
  String action = 'show_safety_info_card',
  bool suppressed = false,
  String senderId = 'other',
  String messageType = 'text',
}) {
  return ChatMessage(
    id: id,
    senderId: senderId,
    receiverId: 'owner',
    roomId: 'other_owner',
    content: id,
    timestamp: timestamp,
    messageType: messageType,
    triggeredByMsgId: id,
    receiverDirective: InterventionDirective(
      action: suppressed ? 'suppressed' : action,
      suppressed: suppressed,
    ),
  );
}

void main() {
  test('initial history is seeded and never replayed', () {
    final tracker = ReceiverInterventionTracker();
    final old = intervention('old-risk', DateTime(2026, 9, 1, 10));

    expect(tracker.ingest(<ChatMessage>[old], otherUserId: 'other'), isNull);
    expect(tracker.historySeeded, isTrue);
    expect(tracker.hasSeen('old-risk'), isTrue);
    expect(tracker.ingest(<ChatMessage>[old], otherUserId: 'other'), isNull);
  });

  test('new batch returns newest once and marks the whole batch seen', () {
    final tracker = ReceiverInterventionTracker();
    tracker.ingest(const <ChatMessage>[], otherUserId: 'other');
    final first = intervention('risk-1', DateTime(2026, 9, 1, 10, 0, 1));
    final latest = intervention('risk-2', DateTime(2026, 9, 1, 10, 0, 2));

    final selected = tracker.ingest(<ChatMessage>[
      first,
      latest,
    ], otherUserId: 'other');

    expect(selected?.triggeredByMsgId, 'risk-2');
    expect(tracker.hasSeen('risk-1'), isTrue);
    expect(tracker.hasSeen('risk-2'), isTrue);
    expect(
      tracker.ingest(<ChatMessage>[first, latest], otherUserId: 'other'),
      isNull,
    );
  });

  test('suppressed and ambient directives never become top cards', () {
    final tracker = ReceiverInterventionTracker();
    tracker.ingest(const <ChatMessage>[], otherUserId: 'other');
    final suppressed = intervention(
      'suppressed',
      DateTime(2026, 9, 1, 10),
      suppressed: true,
    );
    final ambient = intervention(
      'ambient',
      DateTime(2026, 9, 1, 10, 0, 1),
      action: 'show_ambient_icon',
    );

    expect(
      tracker.ingest(<ChatMessage>[suppressed, ambient], otherUserId: 'other'),
      isNull,
    );
  });
}
