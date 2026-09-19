import '../ayue_v3_api_service.dart';
import 'app_voice_models.dart';

List<Map<String, String>> voicePlaceRecommendations(Iterable<dynamic> cards) =>
    [
      for (final card in cards.whereType<Map>().take(12))
        if ((card['name']?.toString().trim() ?? '').isNotEmpty)
          {
            for (final field in const ['name', 'category', 'address_summary'])
              field: (card[field]?.toString() ?? '').trim(),
          },
    ];

AppVoiceActionResult ayueVoiceResult(
  AyueV3FinalResponse response, {
  String emptyMessage = '阿月這次沒有文字回覆。',
}) {
  final messages = response.messages
      .where((item) => item.trim().isNotEmpty)
      .join('\n\n');
  final reply = messages.isNotEmpty ? messages : response.reply.trim();
  final places = voicePlaceRecommendations(response.placeCards);
  if (reply.isEmpty && places.isEmpty) {
    return AppVoiceActionResult.failure(emptyMessage);
  }
  return AppVoiceActionResult.success(
    reply.isEmpty ? '推薦地點已整理在畫面上。' : reply,
    data: {'recommendations': places},
  );
}
