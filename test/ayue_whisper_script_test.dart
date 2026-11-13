import 'package:dating_app/services/app_voice/ayue_whisper_script_history.dart';
import 'package:dating_app/services/app_voice/ayue_whisper_script_preferences.dart';
import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AyueWhisperScriptPreferences', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AyueWhisperScriptPreferences.instance = AyueWhisperScriptPreferences();
    });

    test('defaults are disabled and empty', () async {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.load();
      final state = preferences.stateFor('owner|other');
      expect(state.enabled, isFalse);
      expect(state.lines, isEmpty);
      expect(state.progress, 0);
      expect(state.hasScript, isFalse);
      expect(state.nextLine, isNull);
    });

    test('enabling requires at least one line', () async {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.load();
      await preferences.setEnabled('owner|other', true);
      expect(preferences.stateFor('owner|other').enabled, isFalse);

      await preferences.setLines('owner|other', const <String>[' 第一句 ']);
      await preferences.setEnabled('owner|other', true);
      final state = preferences.stateFor('owner|other');
      expect(state.enabled, isTrue);
      expect(state.lines, <String>['第一句']);
      expect(state.nextLine, '第一句');
    });

    test(
      'lines are trimmed, filtered, capped and progress stays in range',
      () async {
        final preferences = AyueWhisperScriptPreferences.instance;
        await preferences.load();
        await preferences.setLines('owner|other', <String>[
          ' 第一句 ',
          '',
          '   ',
          '第二句',
          for (
            var index = 0;
            index < AyueWhisperScriptPreferences.maxLines;
            index++
          )
            '第${index + 3}句',
        ]);
        await preferences.setEnabled('owner|other', true);
        var state = preferences.stateFor('owner|other');
        expect(state.lines.length, AyueWhisperScriptPreferences.maxLines);
        expect(state.lines.first, '第一句');
        expect(state.lines[1], '第二句');

        for (var index = 0; index < state.lines.length; index++) {
          await preferences.advanceProgress('owner|other');
        }
        state = preferences.stateFor('owner|other');
        expect(state.progress, state.lines.length);
        expect(state.isFinished, isTrue);
        expect(state.nextLine, isNull);

        await preferences.advanceProgress('owner|other');
        expect(preferences.stateFor('owner|other').progress, state.progress);

        await preferences.setLines('owner|other', const <String>['只剩一句']);
        state = preferences.stateFor('owner|other');
        expect(state.progress, 1);
        expect(state.isFinished, isTrue);
        expect(state.enabled, isTrue);
      },
    );

    test('removing every line disables the script', () async {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.load();
      await preferences.setLines('owner|other', const <String>['第一句']);
      await preferences.setEnabled('owner|other', true);

      await preferences.setLines('owner|other', const <String>['', '  ']);
      final state = preferences.stateFor('owner|other');
      expect(state.lines, isEmpty);
      expect(state.enabled, isFalse);
      expect(state.hasScript, isFalse);
    });

    test('resetProgress returns to the first line', () async {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.load();
      await preferences.setLines('owner|other', const <String>['一', '二']);
      await preferences.setEnabled('owner|other', true);
      await preferences.advanceProgress('owner|other');

      await preferences.resetProgress('owner|other');
      final state = preferences.stateFor('owner|other');
      expect(state.progress, 0);
      expect(state.nextLine, '一');
      expect(state.enabled, isTrue);
    });

    test('rooms are isolated and persisted across reloads', () async {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.load();
      final firstRoom = AyueWhisperScriptPreferences.roomKey(
        userId: 'owner',
        otherUserId: 'other-1',
      );
      final secondRoom = AyueWhisperScriptPreferences.roomKey(
        userId: 'owner',
        otherUserId: 'other-2',
      );
      await preferences.setLines(firstRoom, const <String>['第一句']);
      await preferences.setEnabled(firstRoom, true);
      await preferences.advanceProgress(firstRoom);
      await preferences.setLines(secondRoom, const <String>['另一句']);

      AyueWhisperScriptPreferences.instance = AyueWhisperScriptPreferences();
      final restored = AyueWhisperScriptPreferences.instance;
      await restored.load();
      expect(restored.stateFor(firstRoom).progress, 1);
      expect(restored.stateFor(firstRoom).enabled, isTrue);
      expect(restored.stateFor(secondRoom).progress, 0);
      expect(restored.stateFor(secondRoom).enabled, isFalse);
      expect(firstRoom, 'owner|other-1');
    });
  });

  group('AyueWhisperScriptHistory', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      AyueWhisperScriptHistory.instance = AyueWhisperScriptHistory();
    });

    test('append deduplicates ids and caps each room', () async {
      final history = AyueWhisperScriptHistory.instance;
      const room = 'owner|other';
      for (
        var index = 0;
        index < AyueWhisperScriptHistory.maxRecordsPerRoom + 5;
        index++
      ) {
        await history.append(
          AyueWhisperScriptHistoryRecord(
            id: 'record-$index',
            userText: '訊息 $index',
            ayueText: '台詞 $index',
            lineIndex: index,
            timestamp: 1000 + index.toDouble(),
          ),
          roomKeyValue: room,
        );
      }
      await history.append(
        AyueWhisperScriptHistoryRecord(
          id: 'record-104',
          userText: '重複',
          ayueText: '重複',
          lineIndex: 104,
          timestamp: 0,
        ),
        roomKeyValue: room,
      );

      final records = history.recordsFor(room);
      expect(records.length, AyueWhisperScriptHistory.maxRecordsPerRoom);
      expect(records.first.id, 'record-5');
      expect(records.last.id, 'record-104');
      expect(records.any((record) => record.userText == '重複'), isFalse);
    });

    test('records survive reload and clear removes one room', () async {
      final history = AyueWhisperScriptHistory.instance;
      await history.append(
        const AyueWhisperScriptHistoryRecord(
          id: 'one',
          userText: '你好',
          ayueText: '你好呀',
          lineIndex: 0,
          timestamp: 500,
        ),
        roomKeyValue: 'owner|other-1',
      );
      await history.append(
        const AyueWhisperScriptHistoryRecord(
          id: 'two',
          userText: '另一間',
          ayueText: '另一句',
          lineIndex: 1,
          timestamp: 600,
        ),
        roomKeyValue: 'owner|other-2',
      );

      AyueWhisperScriptHistory.instance = AyueWhisperScriptHistory();
      final restored = AyueWhisperScriptHistory.instance;
      await restored.load();
      expect(restored.recordsFor('owner|other-1').single.userText, '你好');
      expect(restored.recordsFor('owner|other-2').single.userText, '另一間');

      await restored.clear(roomKeyValue: 'owner|other-1');
      expect(restored.recordsFor('owner|other-1'), isEmpty);
      expect(restored.recordsFor('owner|other-2'), hasLength(1));
    });
  });

  test('scripted final response is safe for voice callbacks', () {
    final response = AyueV3FinalResponse.scripted('這是一句腳本台詞');

    expect(response.reply, '這是一句腳本台詞');
    expect(response.messages, <String>['這是一句腳本台詞']);
    expect(response.presentationBlocks, isEmpty);
    expect(response.calendarStateChanged, isFalse);
    expect(response.choicePrompt, isNull);
    expect(response.agentVersion, 'whisper-script');
  });
}
