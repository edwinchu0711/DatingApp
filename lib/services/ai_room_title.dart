import 'package:characters/characters.dart';

/// A local preview is deliberately separate from the server's canonical title.
/// It never changes needs_title or gets sent to the rename endpoint.
String aiRoomTitlePreview(Iterable<String> userMessages) {
  for (final message in userMessages) {
    final text = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) continue;
    return text.characters.length > 28 ? '${text.characters.take(28)}…' : text;
  }
  return '';
}

String? aiRoomCanonicalTitle(Map<String, dynamic> room) {
  final title = room['title']?.toString().trim() ?? '';
  if (title.isEmpty) return null;
  if (room['needs_title'] == true &&
      const {'新對話', '新聊天室', '標題產生中', '標題產生中…', '標題產生中...'}.contains(title)) {
    return null;
  }
  return title;
}

bool aiRoomTitlePending(Map<String, dynamic> room) =>
    room['is_legacy'] != true &&
    (room['room_kind'] == null || room['room_kind'] == 'conversation') &&
    room['needs_title'] == true &&
    aiRoomCanonicalTitle(room) == null;

Map<String, dynamic> mergeAiRoomTitle(
  Map<String, dynamic> incoming, {
  Map<String, dynamic> previous = const {},
  String preview = '',
  bool fromCache = false,
}) {
  final previousTitle = aiRoomCanonicalTitle(previous);
  final incomingTitle = aiRoomCanonicalTitle(incoming);
  final result = <String, dynamic>{...incoming};
  if (previousTitle != null && (fromCache || incomingTitle == null)) {
    result['title'] = previousTitle;
  }
  final knownPreview = preview.isNotEmpty
      ? preview
      : previous['local_title_preview']?.toString() ??
            incoming['local_title_preview']?.toString() ??
            '';
  if (knownPreview.isNotEmpty) result['local_title_preview'] = knownPreview;
  return result;
}

String aiRoomDisplayTitle(Map<String, dynamic> room) {
  final title = aiRoomCanonicalTitle(room);
  if (title != null) return title;
  if (room['room_kind'] == 'match_hub') return '阿月牽線';
  if (room['is_legacy'] == true) return '和阿月聊聊';
  final preview = room['local_title_preview']?.toString().trim() ?? '';
  return preview.isNotEmpty ? preview : '新對話';
}
