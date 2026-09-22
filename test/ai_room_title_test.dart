import 'package:dating_app/services/ai_room_cache.dart';
import 'package:dating_app/services/ai_room_title.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'null, blank and placeholder titles remain pending; an empty new room does not',
    () {
      for (final title in [null, '', '   ', '新對話', '標題產生中…']) {
        expect(
          aiRoomTitlePending({'title': title, 'needs_title': true}),
          isTrue,
        );
      }
      expect(
        aiRoomTitlePending({'title': null, 'needs_title': false}),
        isFalse,
      );
      expect(
        aiRoomTitlePending({'title': '已完成的標題', 'needs_title': true}),
        isFalse,
      );
    },
  );

  test('known user text is only a preview and never becomes canonical', () {
    final room = mergeAiRoomTitle({
      'room_id': 'r',
      'title': null,
      'needs_title': true,
    }, preview: aiRoomTitlePreview(['  週末\n想去台南走走  ']));
    expect(aiRoomDisplayTitle(room), '週末 想去台南走走');
    expect(room['title'], isNull);
    expect(room['needs_title'], isTrue);
    final completed = mergeAiRoomTitle({
      'room_id': 'r',
      'title': '台南週末散步',
      'needs_title': false,
    }, previous: room);
    expect(aiRoomDisplayTitle(completed), '台南週末散步');
    expect(aiRoomTitlePending(completed), isFalse);
  });

  test('blank reads and a late disk snapshot cannot replace a real title', () {
    final known = {'title': '真實新標題', 'needs_title': false};
    expect(
      aiRoomDisplayTitle(
        mergeAiRoomTitle({'title': '', 'needs_title': true}, previous: known),
      ),
      '真實新標題',
    );
    expect(
      aiRoomDisplayTitle(
        mergeAiRoomTitle(
          {'title': '磁碟上的舊標題', 'needs_title': false},
          previous: known,
          fromCache: true,
        ),
      ),
      '真實新標題',
    );
  });

  test('preview truncation keeps complete emoji characters', () {
    final text = '${'嗨' * 27}👨‍👩‍👧‍👦再聊';
    expect(aiRoomTitlePreview([text]), '${'嗨' * 27}👨‍👩‍👧‍👦…');
  });

  test(
    'cache roundtrip keeps a local preview separate from canonical metadata',
    () async {
      final cache = AiRoomCacheService();
      await cache.save('title-test-owner', [
        {
          'room_id': 'r',
          'title': '',
          'needs_title': true,
          'local_title_preview': '週末想去台南走走',
        },
      ]);
      final room = (await cache.load('title-test-owner'))!.single.toApiJson();
      expect(room['title'], '');
      expect(room['needs_title'], isTrue);
      expect(aiRoomDisplayTitle(room), '週末想去台南走走');
    },
  );
}
