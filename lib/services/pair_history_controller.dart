import 'chat_service.dart';

/// A window into history: refreshes replace all loaded rows authoritatively,
/// while older pages extend the window. The two operations never race.
class PairHistoryController {
  final ChatService service;
  final String owner;
  final String contact;
  final int pageSize;
  List<Map<String, dynamic>> _rows = [];
  ChatHistoryCursor? _boundary;
  Future<List<ChatMessage>>? _running;
  List<ChatMessage> messages = [];
  bool hasMore = false;
  bool initialized = false;

  PairHistoryController({
    required this.service,
    required this.owner,
    required this.contact,
    this.pageSize = 50,
  });

  ChatHistoryCursor? get boundary => _boundary;

  Future<List<ChatMessage>> refresh() =>
      _running ??= _refresh().whenComplete(() => _running = null);

  Future<List<ChatMessage>> _refresh() async {
    final page = await service.getMessagesPage(
      currentUserId: owner,
      contactId: contact,
      limit: pageSize,
      through: initialized ? _boundary : null,
    );
    _rows = page.rawMessages;
    // If every loaded row was deleted, retain the original lower boundary so
    // the next older-page request can still reach surviving older history.
    _boundary = page.nextBefore ?? _boundary;
    hasMore = page.hasMore;
    initialized = true;
    messages = page.project(owner, contact, rows: _rows);
    return messages;
  }

  Future<List<ChatMessage>> loadOlder() {
    if (_running != null) return _running!;
    if (!initialized) return refresh();
    if (!hasMore || _boundary == null) return Future.value(messages);
    return _running = _loadOlder().whenComplete(() => _running = null);
  }

  Future<List<ChatMessage>> _loadOlder() async {
    final page = await service.getMessagesPage(
      currentUserId: owner,
      contactId: contact,
      limit: pageSize,
      before: _boundary,
    );
    // Existing/newer rows win overlap. The server supplies old-to-new order.
    final seen = <String>{};
    final combined = [...page.rawMessages, ..._rows];
    _rows = combined.reversed
        .where((row) {
          final id = '${row['message_id'] ?? row['id'] ?? row['_id'] ?? ''}';
          return id.isEmpty || seen.add(id);
        })
        .toList()
        .reversed
        .toList();
    _boundary = page.nextBefore ?? _boundary;
    hasMore = page.hasMore;
    // Re-project the complete window against this latest canonical envelope,
    // so paging cannot reactivate an old date card.
    messages = page.project(owner, contact, rows: _rows);
    return messages;
  }
}
