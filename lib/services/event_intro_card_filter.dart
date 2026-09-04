/// Compatibility filter for receiver intros that were incorrectly persisted
/// as proposal cards before the actionable-card delivery contract was tightened.
///
/// Relationship-match intros are stored as ordinary text messages. Therefore
/// any `incoming_match_intro` that reached the UI as a mediator card is a
/// legacy duplicate, including older Event rows that did not yet carry
/// `proposal_namespace`.
bool shouldSuppressEventIntroCard({
  required bool isMediatorCard,
  required Map<String, dynamic> metadata,
}) {
  return isMediatorCard && metadata['event_type'] == 'incoming_match_intro';
}
