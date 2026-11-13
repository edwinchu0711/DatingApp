import 'package:dating_app/services/app_voice/ayue_voice_script_history.dart';
import 'package:dating_app/services/app_voice/ayue_voice_script_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AyueVoiceScriptPreferences', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AyueVoiceScriptPreferences.instance = AyueVoiceScriptPreferences();
    });

    test('defaults are disabled with the prepared fake person', () async {
      final preferences = AyueVoiceScriptPreferences.instance;
      await preferences.load();
      expect(preferences.enabled, isFalse);
      expect(preferences.lines, isEmpty);
      expect(preferences.hasScript, isFalse);
      expect(
        preferences.fakeReason,
        contains('今天也想打球的人'),
      );
      expect(
        preferences.fakeReason,
        contains('想吃牛排'),
      );
      expect(preferences.ayueReply, isNotEmpty);
    });

    test('sessionLines returns null when disabled or empty', () async {
      final preferences = AyueVoiceScriptPreferences.instance;
      await preferences.load();
      expect(await preferences.sessionLines(), isNull);
      await preferences.setLines(<AyueVoiceScriptLine>[
        const AyueVoiceScriptLine(text: '第一句'),
      ]);
      expect(await preferences.sessionLines(), isNull);
      await preferences.setEnabled(true);
      expect(await preferences.sessionLines(), <String>['第一句']);
    });

    test('setLines keeps only non-empty lines and respects the cap', () async {
      final preferences = AyueVoiceScriptPreferences.instance;
      await preferences.load();
      await preferences.setLines(<AyueVoiceScriptLine>[
        for (var index = 0; index < 12; index++)
          AyueVoiceScriptLine(text: index < 3 ? '第${index + 1}句' : ''),
      ]);
      expect(preferences.lines.map((line) => line.text).toList(), <String>[
        '第1句',
        '第2句',
        '第3句',
      ]);
    });

    test('persisted state is restored from SharedPreferences', () async {
      final preferences = AyueVoiceScriptPreferences.instance;
      await preferences.load();
      await preferences.setEnabled(true);
      await preferences.setFakeReason('一個今天也想打球的人');
      await preferences.setAyueReply('推薦給你。');
      await preferences.setLines(<AyueVoiceScriptLine>[
        const AyueVoiceScriptLine(
          text: '今晚想打球嗎？',
          action: AyueVoiceScriptLineAction.matchmaker,
          matchQuery: '幫我找打球的人',
          afterMatchLine: '找到了，我介紹一下這個人！',
        ),
      ]);

      AyueVoiceScriptPreferences.instance = AyueVoiceScriptPreferences();
      final restored = AyueVoiceScriptPreferences.instance;
      await restored.load();
      expect(restored.enabled, isTrue);
      expect(restored.fakeReason, '一個今天也想打球的人');
      expect(restored.ayueReply, '推薦給你。');
      final line = restored.lines.single;
      expect(line.text, '今晚想打球嗎？');
      expect(line.action, AyueVoiceScriptLineAction.matchmaker);
      expect(line.matchQuery, '幫我找打球的人');
      expect(line.afterMatchLine, '找到了，我介紹一下這個人！');
      expect(await restored.sessionLines(), <String>['今晚想打球嗎？']);
    });
  });

  group('AyueVoiceScriptHistory', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AyueVoiceScriptHistory.instance = AyueVoiceScriptHistory();
    });

    test('append keeps one record per exchange id and caps the room',
        () async {
      final history = AyueVoiceScriptHistory.instance;
      const room = 'user1|legacy';
      for (var index = 0; index < 25; index++) {
        await history.append(
          AyueVoiceScriptHistoryRecord(
            id: 'script-$index',
            userText: '訊息 $index',
            ayueText: '回覆',
            cardReason: '一個今天也想打球的人',
            timestamp: 1000.0 + index,
          ),
          roomKeyValue: room,
        );
      }
      final records = history.recordsFor(room);
      expect(records.length, AyueVoiceScriptHistory.maxRecordsPerRoom);
      expect(records.first.id, 'script-5');
      expect(records.last.id, 'script-24');
    });

    test('records survive reload and clear removes a room', () async {
      final history = AyueVoiceScriptHistory.instance;
      await history.append(
        const AyueVoiceScriptHistoryRecord(
          id: 'abc',
          userText: '幫我找打球的人',
          ayueText: '我幫你找到一位很合拍的對象，推薦給你。',
          cardReason: '一個今天也想打球的人',
          timestamp: 500,
        ),
        roomKeyValue: 'me|room-9',
      );

      AyueVoiceScriptHistory.instance = AyueVoiceScriptHistory();
      final restored = AyueVoiceScriptHistory.instance;
      await restored.load();
      final records = restored.recordsFor('me|room-9');
      expect(records, hasLength(1));
      expect(records.single.userText, '幫我找打球的人');

      await restored.clear(roomKeyValue: 'me|room-9');
      expect(restored.recordsFor('me|room-9'), isEmpty);
    });
  });
}