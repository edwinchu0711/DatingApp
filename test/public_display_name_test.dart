import 'package:flutter_test/flutter_test.dart';
import 'package:dating_app/services/public_display_name.dart';
import 'package:dating_app/services/matchmaking_api_service.dart';
import 'package:dating_app/pages/match_chat_page.dart';

void main() {
  test('new canonical name replaces cached placeholder and stale name', () {
    expect(contactNameForDisplay('kkk', cached: '對方'), 'kkk');
    expect(contactNameForDisplay('New', cached: 'Old'), 'New');
    expect(contactNameForDisplay('對方', cached: 'kkk'), 'kkk');
    expect(
      contactNameForDisplay('', cached: 'Old', nameAvailable: false),
      '暱稱暫無法取得',
    );
  });
  test('placeholders and IDs are not actual names', () {
    for (final value in ['', '對方', '(對方)', '（對方）', 'owner-id']) {
      expect(usableContactName(value, userId: 'owner-id'), isNull);
    }
    expect(contactNameForDisplay('owner-id', userId: 'owner-id'), '暱稱暫無法取得');
  });
  test('unavailable names do not become mention text', () {
    expect(
      composeMentionedMessageText(
        text: '你好',
        mentionedIds: ['a', 'b'],
        contacts: [
          {'id': 'a', 'name': '對方'},
          {'id': 'b', 'name': 'kkk'},
        ],
      ),
      '@kkk 你好',
    );
  });
  test('new name availability metadata is optional for old clients', () {
    expect(
      MatchContact.fromJson({'id': 'a', 'name': 'kkk'}).nameAvailable,
      isNull,
    );
    expect(
      MatchContact.fromJson({'id': 'a', 'name_available': false}).nameAvailable,
      isFalse,
    );
  });
}
