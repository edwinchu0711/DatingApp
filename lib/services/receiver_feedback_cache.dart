import 'cache/app_cache.dart';

class ReceiverInterventionCacheState {
  final Map<String, String> feedbackByMessage;
  final DateTime? lastPromptedAt;

  const ReceiverInterventionCacheState({
    this.feedbackByMessage = const <String, String>{},
    this.lastPromptedAt,
  });
}

class ReceiverFeedbackCache {
  static const int maxEntries = 100;
  final AppCache cache;

  ReceiverFeedbackCache({AppCache? cache}) : cache = cache ?? AppCache.instance;

  Future<Map<String, String>> load(String userId, String conversationId) async {
    return (await loadState(userId, conversationId)).feedbackByMessage;
  }

  Future<ReceiverInterventionCacheState> loadState(
    String userId,
    String conversationId,
  ) async {
    final saved = await cache.load(
      userId,
      'intervention-feedback',
      conversationId,
    );
    final raw = saved?['feedback_by_message'];
    final feedback = raw is Map
        ? <String, String>{
            for (final entry in raw.entries)
              if (_isFeedback(entry.value))
                entry.key.toString(): entry.value.toString(),
          }
        : <String, String>{};
    return ReceiverInterventionCacheState(
      feedbackByMessage: feedback,
      lastPromptedAt: DateTime.tryParse(
        saved?['last_prompted_at']?.toString() ?? '',
      ),
    );
  }

  Future<void> merge(
    String userId,
    String conversationId,
    Map<String, String> updates,
  ) async {
    if (updates.isEmpty) return;
    final state = await loadState(userId, conversationId);
    final values = Map<String, String>.from(state.feedbackByMessage);
    for (final entry in updates.entries) {
      if (!_isFeedback(entry.value)) continue;
      values.remove(entry.key);
      values[entry.key] = entry.value;
    }
    while (values.length > maxEntries) {
      values.remove(values.keys.first);
    }
    await cache.save(userId, 'intervention-feedback', conversationId, {
      'feedback_by_message': values,
      if (state.lastPromptedAt != null)
        'last_prompted_at': state.lastPromptedAt!.toIso8601String(),
      'saved_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> markPromptShown(
    String userId,
    String conversationId,
    DateTime promptedAt,
  ) async {
    final state = await loadState(userId, conversationId);
    final current = state.lastPromptedAt;
    final newest = current != null && current.isAfter(promptedAt)
        ? current
        : promptedAt;
    await cache.save(userId, 'intervention-feedback', conversationId, {
      'feedback_by_message': state.feedbackByMessage,
      'last_prompted_at': newest.toIso8601String(),
      'saved_at': DateTime.now().toIso8601String(),
    });
  }

  static bool _isFeedback(Object? value) =>
      value == 'comfortable' || value == 'uncomfortable';
}
