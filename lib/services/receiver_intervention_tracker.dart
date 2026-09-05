import 'chat_service.dart';

/// Tracks receiver safety interventions for one open chat session.
///
/// The first successful history load establishes a baseline and never replays
/// old cards. Later loads return only the newest unseen intervention while
/// marking the whole newly-arrived batch as seen, so polling cannot create a
/// backlog of stale banners.
class ReceiverInterventionTracker {
  final Set<String> _seenIds = <String>{};
  bool _historySeeded = false;
  DateTime? _lastPromptedAt;

  bool get historySeeded => _historySeeded;

  DateTime? get lastPromptedAt => _lastPromptedAt;

  bool hasSeen(String triggeredByMsgId) => _seenIds.contains(triggeredByMsgId);

  void markSeen(String triggeredByMsgId) {
    if (triggeredByMsgId.isNotEmpty) _seenIds.add(triggeredByMsgId);
  }

  void markSeenAll(Iterable<String> triggeredByMsgIds) {
    for (final id in triggeredByMsgIds) {
      markSeen(id);
    }
  }

  void restoreLastPromptedAt(DateTime? value) {
    if (value == null) return;
    final current = _lastPromptedAt;
    if (current == null || value.isAfter(current)) {
      _lastPromptedAt = value;
    }
  }

  void markPrompted(ChatMessage message) {
    markSeen(message.triggeredByMsgId);
    restoreLastPromptedAt(message.timestamp);
  }

  ChatMessage? ingest(
    List<ChatMessage> messages, {
    required String otherUserId,
  }) {
    final candidates = <ChatMessage>[
      for (final message in messages)
        if (_isEligible(message, otherUserId)) message,
    ]..sort((left, right) => right.timestamp.compareTo(left.timestamp));

    if (!_historySeeded) {
      _historySeeded = true;
      for (final candidate in candidates) {
        markSeen(candidate.triggeredByMsgId);
      }
      return null;
    }

    final fresh = <ChatMessage>[
      for (final candidate in candidates)
        if (!hasSeen(candidate.triggeredByMsgId) &&
            (_lastPromptedAt == null ||
                candidate.timestamp.isAfter(_lastPromptedAt!)))
          candidate,
    ];
    for (final candidate in fresh) {
      markSeen(candidate.triggeredByMsgId);
    }
    return fresh.isEmpty ? null : fresh.first;
  }

  bool _isEligible(ChatMessage message, String otherUserId) {
    final directive = message.receiverDirective;
    return !message.isPending &&
        !message.isFailed &&
        message.triggeredByMsgId.isNotEmpty &&
        directive != null &&
        !directive.suppressed &&
        directive.action != 'show_ambient_icon' &&
        (message.senderId == otherUserId || message.messageType == 'system');
  }
}
