import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'public and private choices are embedded in ordinary AI bubbles only',
    () {
      final publicSource = File(
        'lib/pages/match_chat_page.dart',
      ).readAsStringSync();
      final privateSource = File(
        'lib/pages/mediator_private_chat_page.dart',
      ).readAsStringSync();

      final cardGuard = publicSource.indexOf(
        'if (isMediatorCard) return _buildMediatorCard(context);',
      );
      final choiceControl = publicSource.indexOf(
        'ChatChoiceControls(',
        cardGuard,
      );
      expect(cardGuard, greaterThanOrEqualTo(0));
      expect(choiceControl, greaterThan(cardGuard));
      expect(
        publicSource.substring(
          publicSource.indexOf('Widget _buildMediatorCard'),
          publicSource.indexOf('class _InfoSurface'),
        ),
        isNot(contains('ChatChoiceControls(')),
      );
      expect(
        privateSource,
        contains("rawChoice: entry.metadata['choice_prompt']"),
      );
      expect(
        publicSource,
        contains(
          "_showsAssessmentStatus && _assessmentState != 'awaiting_commit'",
        ),
      );
    },
  );

  test('choice processing keeps typing enabled while blocking send', () {
    for (final page in ['match_chat_page', 'mediator_private_chat_page']) {
      final source = File(
        'lib/pages/$page.dart',
      ).readAsStringSync().replaceAll(RegExp(r'\s+'), '');
      expect(source, contains('(!_isSending||_processingChoiceId!=null)'));
      expect(source, contains('roomActionsEnabled'));
      expect(source, contains('_isSending?null:'));
    }
  });

  test(
    'public Ayue supports versioned inline confirmation layout with legacy fallback',
    () {
      final source = File('lib/pages/match_chat_page.dart').readAsStringSync();
      expect(source, contains("metadata['interaction_blocks_v1']"));
      expect(source, contains("'primary_write_confirmation'"));
      expect(source, contains('_buildInlineConfirmation'));
      expect(source, contains('interactionContent == null'));
      expect(source, contains('_hubOnlyChoiceNoticeOrControls'));
    },
  );
}
