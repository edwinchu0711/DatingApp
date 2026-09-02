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
    final publicSource = File(
      'lib/pages/match_chat_page.dart',
    ).readAsStringSync();
    final privateSource = File(
      'lib/pages/mediator_private_chat_page.dart',
    ).readAsStringSync();

    expect(
      publicSource,
      contains('(!_isSending || _processingChoiceId != null)'),
    );
    expect(
      privateSource,
      contains('enabled: !_isSending || _processingChoiceId != null'),
    );
    expect(
      publicSource,
      contains('disabled || _isSending ? null : _sendMessage'),
    );
    expect(privateSource, contains('onPressed: _isSending ? null'));
  });
}
