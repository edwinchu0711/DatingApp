import '../ayue_v3_api_service.dart';
import 'app_voice_models.dart';

List<Map<String, String>> voicePlaceRecommendations(Iterable<dynamic> cards) =>
    [
      for (final card in cards.whereType<Map>().take(12))
        if ((card['name']?.toString().trim() ?? '').isNotEmpty)
          {
            for (final field in const ['name', 'category', 'address_summary'])
              field: (card[field]?.toString() ?? '').trim(),
            ...voiceVerifiedPlaceFacts(card),
          },
    ];

Map<String, String> voiceVerifiedPlaceFacts(Map card) {
  final result = <String, String>{};
  final provider = card['provider'];
  if (!const {'google', 'openstreetmap'}.contains(provider)) return result;
  result['provider'] = '$provider';
  final url = Uri.tryParse('${card['map_url'] ?? ''}');
  if (url?.scheme == 'https' &&
      const {
        'www.google.com',
        'google.com',
        'maps.google.com',
        'maps.app.goo.gl',
        'www.openstreetmap.org',
        'openstreetmap.org',
      }.contains(url?.host)) {
    result['map_url'] = url.toString();
  }
  final price = card['price_range'];
  if (price is Map) {
    String? money(dynamic raw) {
      if (raw is! Map ||
          raw['units'] is! num ||
          !RegExp(r'^[A-Z]{3}$').hasMatch('${raw['currency_code']}')) {
        return null;
      }
      final units =
          (raw['units'] as num).toDouble() +
          ((raw['nanos'] as num?)?.toDouble() ?? 0) / 1e9;
      if (!units.isFinite || units < 0 || units > 1000000) return null;
      return '${raw['currency_code']} ${units.toStringAsFixed(0)}';
    }

    final low = money(price['start_price']), high = money(price['end_price']);
    if (low != null || high != null) {
      result['price_summary'] =
          '來源標示價格：${[low, high].whereType<String>().join('～')}（實際消費待確認）';
    }
    if (low?.startsWith('TWD ') == true) {
      result['price_min_twd'] = low!.substring(4);
    }
    if (high?.startsWith('TWD ') == true) {
      result['price_max_twd'] = high!.substring(4);
    }
  }
  final level = const {
    'free': '免費',
    'inexpensive': '較低',
    'moderate': '中等',
    'expensive': '較高',
    'very_expensive': '高價位',
  }[card['price_level']];
  if (!result.containsKey('price_summary') && level != null) {
    result['price_summary'] = '來源標示價位：$level（實際消費待確認）';
  }
  final hours = card['opening_hours'];
  if (hours is Map && hours['weekday_descriptions'] is List) {
    final rows = (hours['weekday_descriptions'] as List)
        .whereType<String>()
        .take(7)
        .map((s) => s.length > 120 ? s.substring(0, 120) : s)
        .toList();
    if (rows.isNotEmpty) {
      result['hours_summary'] = '一般營業時間：${rows.join('；')}。當日例外待確認。';
    }
  }
  final walking = card['walking_duration_seconds'];
  if (walking is num && walking.isFinite && walking >= 0 && walking <= 86400) {
    result['walking_summary'] = '來源估計步行約 ${(walking / 60).ceil()} 分鐘，起點依本次搜尋條件';
  }
  return result;
}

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
