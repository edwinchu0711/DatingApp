import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('lib/pages/match_chat_page.dart').readAsStringSync();

  test(
    'history entries prefer the durable message id with legacy fallbacks',
    () {
      final entryMethodStart = source.indexOf('_ChatEntry _entryFromMessage(');
      final entryMethodEnd = source.indexOf(
        'static const _localProactiveSourceEntryKey',
        entryMethodStart,
      );
      expect(entryMethodStart, greaterThan(0));
      expect(entryMethodEnd, greaterThan(entryMethodStart));
      final entryMethod = source.substring(entryMethodStart, entryMethodEnd);

      expect(entryMethod, contains("message['message_id']"));
      expect(entryMethod, contains("message['_id']"));
      expect(entryMethod, contains("message['id']"));
    },
  );

  test('chat dedupe uses message ids and a scoped legacy proposal key', () {
    final identityStart = source.indexOf('String? _chatEntryIdentity(');
    final dedupeEnd = source.indexOf(
      'bool _mergeProactiveSourceEntry(',
      identityStart,
    );
    expect(identityStart, greaterThan(0));
    expect(dedupeEnd, greaterThan(identityStart));
    final dedupeSource = source.substring(identityStart, dedupeEnd);

    expect(dedupeSource, contains("'message_id:"));
    expect(dedupeSource, contains("eventType != 'match_proposal_ready'"));
    expect(dedupeSource, contains("metadata['focus_match_id']"));
    expect(dedupeSource, contains("metadata['source_room_id']"));
    expect(dedupeSource, contains('indexByIdentity'));
    expect(dedupeSource, isNot(contains('entry.text')));
  });

  test('legacy proposal identity keeps different match ids distinct', () {
    final identityStart = source.indexOf('String? _chatEntryIdentity(');
    final identityEnd = source.indexOf(
      'List<_ChatEntry> _deduplicateChatEntries',
      identityStart,
    );
    final identity = source.substring(identityStart, identityEnd);
    expect(identity, contains('focusMatchId'));
    expect(identity, contains('sourceRoomId'));
    expect(identity, contains("'legacy:"));
  });
}
