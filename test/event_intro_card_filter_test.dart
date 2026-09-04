import 'package:flutter_test/flutter_test.dart';

import 'package:dating_app/services/event_intro_card_filter.dart';

void main() {
  test('suppresses only legacy Event intro mediator cards', () {
    const eventIntro = <String, dynamic>{
      'event_type': 'incoming_match_intro',
      'proposal_namespace': 'event_invitation',
    };

    expect(
      shouldSuppressEventIntroCard(isMediatorCard: true, metadata: eventIntro),
      isTrue,
    );
    expect(
      shouldSuppressEventIntroCard(isMediatorCard: false, metadata: eventIntro),
      isFalse,
    );
    expect(
      shouldSuppressEventIntroCard(
        isMediatorCard: true,
        metadata: const {'event_type': 'incoming_match_intro'},
      ),
      isTrue,
      reason: 'legacy Event intro cards did not contain proposal_namespace',
    );
    expect(
      shouldSuppressEventIntroCard(
        isMediatorCard: false,
        metadata: const {
          'event_type': 'incoming_match_intro',
          'proposal_namespace': 'relationship_match',
        },
      ),
      isFalse,
      reason: 'relationship intros are ordinary text messages',
    );
    expect(
      shouldSuppressEventIntroCard(
        isMediatorCard: true,
        metadata: const {
          'event_type': 'incoming_match_interest',
          'proposal_namespace': 'event_invitation',
        },
      ),
      isFalse,
    );
  });
}
