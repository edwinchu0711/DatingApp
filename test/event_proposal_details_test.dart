import 'package:dating_app/widgets/event_proposal_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

int utcSeconds(int day, int hour, [int minute = 0, int second = 0]) =>
    DateTime.utc(2026, 9, day, hour, minute, second).millisecondsSinceEpoch ~/
    1000;

Map<String, dynamic> sampleEvent() => {
  'title': '港邊音樂市集',
  'category': '市集',
  'region': '高雄',
  'venue': '駁二藝術特區',
  'starts_at': utcSeconds(14, 16),
  'ends_at': utcSeconds(15, 15, 59, 59),
  'time_precision': 'date',
  'source_url': 'https://example.com/events/market',
  'event_id': 'private-graph-id',
  'other_user_id': 'private-person-id',
};

Future<void> renderEvent(
  WidgetTester tester,
  Map<String, dynamic> event, {
  Future<bool> Function(Uri)? openSource,
  double width = 300,
  double textScale = 1,
  VoidCallback? onAccept,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  EventProposalDetails(event: event, openSource: openSource),
                  if (onAccept != null)
                    TextButton(onPressed: onAccept, child: const Text('接受')),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('accepted chat cards require a grounded system Event snapshot', () {
    final event = eventAcceptedChatCardEvent(
      messageType: 'system',
      metadata: {
        'event_type': 'event_invitation_accepted',
        'event': sampleEvent(),
      },
    );
    expect(event?['title'], '港邊音樂市集');
    expect(
      eventAcceptedChatCardEvent(
        messageType: 'text',
        metadata: {
          'event_type': 'event_invitation_accepted',
          'event': sampleEvent(),
        },
      ),
      isNull,
    );
    expect(
      eventAcceptedChatCardEvent(
        messageType: 'system',
        metadata: const {'event_type': 'event_invitation_accepted'},
      ),
      isNull,
    );
  });

  testWidgets('accepted chat card shows an Ayue opener and Event details', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            child: EventAcceptedChatCard(
              event: sampleEvent(),
              message: '你們都對「港邊音樂市集」有興趣。',
            ),
          ),
        ),
      ),
    );

    expect(find.text('阿月把活動接上了'), findsOneWidget);
    expect(find.text('你們都對「港邊音樂市集」有興趣。'), findsOneWidget);
    expect(find.text('港邊音樂市集'), findsOneWidget);
    expect(find.text('地點：駁二藝術特區'), findsOneWidget);
    expect(find.byIcon(Icons.celebration_outlined), findsOneWidget);
  });

  test('date-only Unix seconds become Taiwan dates without invented times', () {
    final label = formatEventProposalSchedule(sampleEvent());
    expect(label, '2026/09/15');
    expect(label, isNot(contains('00:00')));
    expect(label, isNot(contains('23:59')));
  });

  test('dated ranges and explicit times retain their precision', () {
    expect(
      formatEventProposalSchedule({
        ...sampleEvent(),
        'ends_at': utcSeconds(16, 15, 59, 59),
      }),
      '2026/09/15 ～ 2026/09/16',
    );
    expect(
      formatEventProposalSchedule({
        ...sampleEvent(),
        'time_precision': 'datetime',
        'starts_at': utcSeconds(15, 10),
        'ends_at': utcSeconds(15, 12),
      }),
      '2026/09/15 18:00 ～ 20:00',
    );
    expect(
      formatEventProposalSchedule({
        ...sampleEvent(),
        'time_precision': 'datetime',
        'starts_at': utcSeconds(15, 15, 30),
        'ends_at': utcSeconds(15, 17),
      }),
      '2026/09/15 23:30 ～ 2026/09/16 01:00',
    );
  });

  test(
    'multi-session cards show the actual bounded sessions, not one fake range',
    () {
      final label = formatEventProposalSchedule({
        ...sampleEvent(),
        'sessions': [
          {'starts_at': utcSeconds(14, 16), 'time_precision': 'date'},
          {
            'starts_at': utcSeconds(16, 10),
            'ends_at': utcSeconds(16, 12),
            'time_precision': 'datetime',
          },
        ],
      });
      expect(label, '2026/09/15\n2026/09/16 18:00 ～ 20:00');
      final bounded = formatEventProposalSchedule({
        'sessions': List.generate(
          12,
          (index) => {
            'starts_at': utcSeconds(index + 1, 16),
            'time_precision': 'date',
          },
        ),
      });
      expect(bounded.split('\n'), hasLength(8));
    },
  );

  test('malformed, missing and extreme timestamps do not crash the card', () {
    for (final value in [
      null,
      0,
      -1,
      'invalid',
      true,
      double.nan,
      double.infinity,
      1e308,
    ]) {
      expect(formatEventProposalSchedule({'starts_at': value}), '日期待確認');
    }
    expect(
      formatEventProposalSchedule({
        'starts_at': utcSeconds(15, 10).toString(),
        'ends_at': utcSeconds(14, 10),
        'time_precision': 'datetime',
      }),
      '2026/09/15 18:00',
    );
  });

  test('only bounded public HTTP source links are available', () {
    for (final url in [
      'https://example.com/event',
      'http://events.example.com/event',
    ]) {
      expect(eventProposalSourceUri({'source_url': url}), Uri.parse(url));
    }
    for (final url in [
      '',
      'javascript:alert(1)',
      'data:text/html,unsafe',
      'ftp://example.com/event',
      'http://localhost/event',
      'http://127.0.0.1/event',
      'http://192.168.1.2/event',
      'http://[::1]/event',
      'http://events.local/event',
      'http://events.localhost/event',
      'http://intranet/event',
      'https://user:password@example.com/event',
      'https://example.com/${'x' * 501}',
    ]) {
      expect(eventProposalSourceUri({'source_url': url}), isNull, reason: url);
    }
  });

  testWidgets(
    'card shows public event details and launches its source on demand',
    (tester) async {
      final opened = <Uri>[];
      await renderEvent(
        tester,
        sampleEvent(),
        openSource: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      expect(find.text('港邊音樂市集'), findsOneWidget);
      expect(find.text('市集 · 高雄'), findsOneWidget);
      expect(find.text('2026/09/15'), findsOneWidget);
      expect(find.text('地點：駁二藝術特區'), findsOneWidget);
      expect(find.textContaining('private-'), findsNothing);
      expect(opened, isEmpty);
      await tester.tap(find.text('查看活動來源'));
      await tester.pump();
      expect(opened.single, Uri.parse('https://example.com/events/market'));
    },
  );

  testWidgets('unavailable source opening leaves acceptance controls usable', (
    tester,
  ) async {
    var accepted = false;
    await renderEvent(
      tester,
      sampleEvent(),
      openSource: (_) async => throw StateError('unavailable'),
      onAccept: () => accepted = true,
    );
    await tester.tap(find.text('查看活動來源'));
    await tester.pumpAndSettle();
    expect(find.text('目前無法開啟活動來源，請稍後再試。'), findsOneWidget);
    await tester.tap(find.text('接受'));
    await tester.pump();
    expect(accepted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsafe source links are hidden', (tester) async {
    await renderEvent(tester, {
      ...sampleEvent(),
      'source_url': 'javascript:alert(1)',
    });
    expect(find.text('查看活動來源'), findsNothing);
  });

  testWidgets('long details and enlarged text fit a narrow card', (
    tester,
  ) async {
    await renderEvent(
      tester,
      {
        ...sampleEvent(),
        'title': '高雄公開活動與一起認識彼此的音樂市集' * 8,
        'venue': '駁二藝術特區與港邊活動場地' * 8,
      },
      width: 230,
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('查看活動來源'), findsOneWidget);
  });
}
