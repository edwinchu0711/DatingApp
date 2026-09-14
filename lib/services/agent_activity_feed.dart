enum AgentActivityStatus { active, completed, failed }

class AgentActivityEntry {
  final String text;
  final AgentActivityStatus status;

  const AgentActivityEntry({required this.text, required this.status});

  AgentActivityEntry withStatus(AgentActivityStatus nextStatus) =>
      AgentActivityEntry(text: text, status: nextStatus);
}

/// A lightweight projection of events that the agent already emits.
///
/// This never asks the model for extra narration. It only turns real runtime
/// events into a short, user-facing activity feed while the answer is pending.
class AgentActivityFeed {
  static const String openingText = '我先把你的需求看清楚，免得答歪。';
  static const int maxVisibleEntries = 3;

  final List<AgentActivityEntry> entries;

  const AgentActivityFeed._(this.entries);

  factory AgentActivityFeed.start() => const AgentActivityFeed._([
    AgentActivityEntry(text: openingText, status: AgentActivityStatus.active),
  ]);

  AgentActivityFeed advance(String? rawText) {
    final text = _friendlyText(rawText);
    if (text.isEmpty) return this;
    if (entries.isNotEmpty && entries.last.text == text) return this;

    final next = List<AgentActivityEntry>.of(entries);
    if (next.isNotEmpty && next.last.status == AgentActivityStatus.active) {
      next[next.length - 1] = next.last.withStatus(
        AgentActivityStatus.completed,
      );
    }
    next.add(
      AgentActivityEntry(text: text, status: AgentActivityStatus.active),
    );
    return AgentActivityFeed._(_visibleTail(next));
  }

  AgentActivityFeed finishTool({required bool succeeded}) {
    final next = List<AgentActivityEntry>.of(entries);
    if (next.isNotEmpty && next.last.status == AgentActivityStatus.active) {
      next[next.length - 1] = next.last.withStatus(
        succeeded ? AgentActivityStatus.completed : AgentActivityStatus.failed,
      );
    }
    next.add(
      AgentActivityEntry(
        text: succeeded ? '線索拿到了，我正在把答案拼起來。' : '這條線索沒接上，我換個方向繼續找。',
        status: AgentActivityStatus.active,
      ),
    );
    return AgentActivityFeed._(_visibleTail(next));
  }

  static List<AgentActivityEntry> _visibleTail(
    List<AgentActivityEntry> entries,
  ) {
    if (entries.length <= maxVisibleEntries) {
      return List<AgentActivityEntry>.unmodifiable(entries);
    }
    return List<AgentActivityEntry>.unmodifiable(
      entries.sublist(entries.length - maxVisibleEntries),
    );
  }

  static String _friendlyText(String? value) {
    var text = value?.trim() ?? '';
    if (text.isEmpty) return '';
    if (text.startsWith('阿月正在')) {
      text = '我正在${text.substring('阿月正在'.length)}';
    } else if (text.startsWith('阿月')) {
      text = '我${text.substring('阿月'.length)}';
    }
    if (text.endsWith('…') ||
        text.endsWith('...') ||
        text.endsWith('。') ||
        text.endsWith('！') ||
        text.endsWith('？')) {
      return text;
    }
    return '$text。';
  }
}
