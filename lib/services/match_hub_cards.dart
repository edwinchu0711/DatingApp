/// Invitation-only projections. Chat messages are never inbox entries.
String hubMatchId(Map<String, dynamic> card) =>
    '${card['match_id'] ?? ''}'.trim();

int hubRevision(Map<String, dynamic> card) =>
    int.tryParse('${card['proposal_revision'] ?? 0}') ?? 0;

String hubStatus(Map<String, dynamic> card) {
  final explicit = '${card['canonical_status'] ?? card['status'] ?? ''}';
  if (explicit.isNotEmpty) return explicit;
  // Older status endpoints only returned the viewer's live stage. A generic
  // "completed" stage is never evidence of acceptance or rejection.
  return switch (card['stage']) {
    'waiting_user' => 'draft',
    'incoming_decision' || 'waiting_other' => 'pending',
    _ => 'unknown',
  };
}

bool isTerminalHubInvitation(Map<String, dynamic> card) => const {
  'accepted',
  'declined',
  'cancelled',
  'expired',
  'unavailable',
}.contains(hubStatus(card));

String hubInvitationTopic(Map<String, dynamic> card) =>
    '${card['invitation_topic'] ?? ''}'.trim();

enum HubInvitationKind { person, topic, event }

HubInvitationKind hubInvitationKind(Map<String, dynamic> card) =>
    isHubEvent(card) || card['match_source_kind'] == 'event'
    ? HubInvitationKind.event
    : card['match_source_kind'] == 'requested_topic' ||
          hubInvitationTopic(card).isNotEmpty
    ? HubInvitationKind.topic
    : HubInvitationKind.person;

bool isCurrentHubInvitation(Map<String, dynamic> card) =>
    const {'draft', 'pending'}.contains(hubStatus(card));

bool canReplyToHubInvitation(Map<String, dynamic> card) =>
    isCurrentHubInvitation(card) &&
    const {'waiting_user', 'incoming_decision'}.contains(card['stage']);

bool isHubEvent(Map<String, dynamic> card) =>
    card['proposal_namespace'] == 'event_invitation' || card['event'] is Map;

String hubStatusLabel(Map<String, dynamic> card) {
  switch (hubStatus(card)) {
    case 'accepted':
      return isHubEvent(card) ? '你們都對這個活動有興趣' : '你們都願意認識';
    case 'declined':
      return card['decision_action'] == 'cancel' ? '已撤回' : '已婉拒';
    case 'cancelled':
      return '已撤回';
    case 'expired':
      return '已過期';
    case 'unavailable':
      return '邀請已無法查看';
    case 'draft':
    case 'pending':
      return canReplyToHubInvitation(card) ? '待你回覆' : '等待對方回覆';
    default:
      return '邀請狀態待確認';
  }
}

List<Map<String, dynamic>> hubHistoryCards(Object? messages) {
  final cards = <String, Map<String, dynamic>>{};
  if (messages is! List) return [];
  for (final message in messages.whereType<Map>()) {
    if (message['message_type'] != 'mediator_card') continue;
    final meta = message['metadata'];
    if (meta is! Map) continue;
    final matches = meta['matches'];
    final proposal =
        matches is List && matches.isNotEmpty && matches.first is Map
        ? Map<String, dynamic>.from(matches.first as Map)
        : <String, dynamic>{};
    final id = '${meta['match_id'] ?? proposal['match_id'] ?? ''}'.trim();
    if (id.isEmpty) continue;
    final card = <String, dynamic>{
      ...proposal,
      ...Map<String, dynamic>.from(meta),
      'match_id': id,
      'updated_at': message['timestamp'] ?? proposal['updated_at'] ?? 0,
    };
    final previous = cards[id];
    if (previous == null || _newerHubCard(card, previous)) cards[id] = card;
  }
  return cards.values.toList();
}

bool _newerHubCard(Map<String, dynamic> incoming, Map<String, dynamic> prior) {
  final incomingKnown =
      isCurrentHubInvitation(incoming) || isTerminalHubInvitation(incoming);
  final priorKnown =
      isCurrentHubInvitation(prior) || isTerminalHubInvitation(prior);
  if (incomingKnown != priorKnown) return incomingKnown;
  if (hubRevision(incoming) != hubRevision(prior)) {
    return hubRevision(incoming) > hubRevision(prior);
  }
  // A cached/live draft must never revive a terminal card at the same revision.
  if (isCurrentHubInvitation(incoming) != isCurrentHubInvitation(prior)) {
    return !isCurrentHubInvitation(incoming);
  }
  final time = double.tryParse('${incoming['updated_at'] ?? 0}') ?? 0;
  final previousTime = double.tryParse('${prior['updated_at'] ?? 0}') ?? 0;
  return time >= previousTime;
}

List<Map<String, dynamic>> mergeHubCards(
  Iterable<Map<String, dynamic>> canonical,
  Iterable<Map<String, dynamic>> localDecisions,
) {
  final result = <String, Map<String, dynamic>>{};
  for (final card in [...canonical, ...localDecisions]) {
    final id = hubMatchId(card);
    if (id.isEmpty) continue;
    final previous = result[id];
    if (previous == null || _newerHubCard(card, previous)) {
      result[id] = Map<String, dynamic>.from(card);
    }
  }
  final cards = result.values.toList();
  cards.sort((a, b) {
    final priorityA = canReplyToHubInvitation(a)
        ? 0
        : isCurrentHubInvitation(a)
        ? 1
        : 2;
    final priorityB = canReplyToHubInvitation(b)
        ? 0
        : isCurrentHubInvitation(b)
        ? 1
        : 2;
    if (priorityA != priorityB) return priorityA.compareTo(priorityB);
    final timeA = double.tryParse('${a['updated_at'] ?? 0}') ?? 0;
    final timeB = double.tryParse('${b['updated_at'] ?? 0}') ?? 0;
    return timeB.compareTo(timeA);
  });
  return cards;
}
