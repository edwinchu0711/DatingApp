/// The caller declares a COMPLETE synthetic server inventory, never a cache.
Map<String, dynamic> preferenceSourceFixture(
  List<Map<String, dynamic>> memories,
) {
  final items = [
    for (final m in memories)
      {
        'key': m['key'],
        'text': m['semantic_text'] ?? m['label'],
        'polarity': {'avoid', 'dislike'}.contains(m['stance'])
            ? 'AVOIDS'
            : 'PREFERS',
        'identity_status': 'verified_v2',
      },
  ];
  return {
    'complete': true,
    'revision': 1,
    'source_token': 'fixture-source-receipt',
    'bootstrap_enabled': false,
    'status': 'current',
    'items': items,
    'prefers': [
      for (final i in items)
        if (i['polarity'] == 'PREFERS') i['text'],
    ],
    'avoids': [
      for (final i in items)
        if (i['polarity'] == 'AVOIDS') i['text'],
    ],
  };
}
