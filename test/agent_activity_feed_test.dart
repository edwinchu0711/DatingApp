import 'package:dating_app/services/agent_activity_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('activity feed narrates real events without inventing extra work', () {
    var feed = AgentActivityFeed.start();

    expect(feed.entries.single.text, AgentActivityFeed.openingText);
    expect(feed.entries.single.status, AgentActivityStatus.active);

    feed = feed.advance('阿月正在確認你的行事曆…');
    expect(feed.entries.first.status, AgentActivityStatus.completed);
    expect(feed.entries.last.text, '我正在確認你的行事曆…');
    expect(feed.entries.last.status, AgentActivityStatus.active);

    feed = feed.finishTool(succeeded: true);
    expect(
      feed.entries[feed.entries.length - 2].status,
      AgentActivityStatus.completed,
    );
    expect(feed.entries.last.text, '線索拿到了，我正在把答案拼起來。');
  });

  test(
    'activity feed marks failed tools and keeps the visible log bounded',
    () {
      var feed = AgentActivityFeed.start()
          .advance('第一步')
          .finishTool(succeeded: false);
      expect(
        feed.entries.any((entry) => entry.status == AgentActivityStatus.failed),
        isTrue,
      );

      feed = feed.advance('第二步').finishTool(succeeded: true).advance('第三步');

      expect(feed.entries, hasLength(AgentActivityFeed.maxVisibleEntries));
      expect(feed.entries.last.text, '第三步。');
      expect(feed.entries.last.status, AgentActivityStatus.active);
    },
  );

  test('duplicate runtime events do not create duplicate activity rows', () {
    final feed = AgentActivityFeed.start()
        .advance(AgentActivityFeed.openingText)
        .advance(AgentActivityFeed.openingText);

    expect(feed.entries, hasLength(1));
  });
}
