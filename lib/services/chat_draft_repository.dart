import 'cache/app_cache.dart';

enum ManualChatDelivery { sending, unknown, notSent, blocked }

/// A device-local attempt keeps its identifier until delivery is confirmed.
class ManualChatAttempt {
  final String id;
  final String text;
  final DateTime createdAt;
  final ManualChatDelivery delivery;

  const ManualChatAttempt({
    required this.id,
    required this.text,
    required this.createdAt,
    required this.delivery,
  });

  ManualChatAttempt withDelivery(ManualChatDelivery value) => ManualChatAttempt(
    id: id,
    text: text,
    createdAt: createdAt,
    delivery: value,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'created_at': createdAt.toIso8601String(),
    // Closing the app during HTTP leaves delivery uncertain, never retryable.
    'delivery': delivery == ManualChatDelivery.sending
        ? ManualChatDelivery.unknown.name
        : delivery.name,
  };

  static ManualChatAttempt? fromJson(Map value) {
    final id = value['id'];
    final text = value['text'];
    final createdAt = DateTime.tryParse('${value['created_at'] ?? ''}');
    if (id is! String || id.isEmpty || text is! String || createdAt == null) {
      return null;
    }
    final delivery = switch (value['delivery']) {
      'notSent' => ManualChatDelivery.notSent,
      'blocked' => ManualChatDelivery.blocked,
      _ => ManualChatDelivery.unknown,
    };
    return ManualChatAttempt(
      id: id,
      text: text,
      createdAt: createdAt,
      delivery: delivery,
    );
  }
}

class ChatDraftSnapshot {
  final String text;
  final List<ManualChatAttempt> attempts;
  const ChatDraftSnapshot({this.text = '', this.attempts = const []});
}

/// Uses the existing account cache so logout revokes late writes and removes
/// private drafts together with the rest of that account's local data.
class ChatDraftRepository {
  final AppCache cache;
  ChatDraftRepository({AppCache? cache}) : cache = cache ?? AppCache.instance;

  Future<ChatDraftSnapshot> load(String owner, String contact) async {
    final value = await cache.load(owner, 'chat_drafts', contact);
    if (value == null) return const ChatDraftSnapshot();
    return ChatDraftSnapshot(
      text: value['text'] is String ? value['text'] as String : '',
      attempts: [
        for (final raw
            in (value['attempts'] as List? ?? const []).whereType<Map>())
          ?ManualChatAttempt.fromJson(raw),
      ],
    );
  }

  Future<void> save(
    String owner,
    String contact,
    ChatDraftSnapshot snapshot, {
    required int ticket,
  }) => cache.save(owner, 'chat_drafts', contact, {
    'text': snapshot.text,
    'attempts': snapshot.attempts.map((attempt) => attempt.toJson()).toList(),
  }, ticket: ticket);
}
