import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('private Ayue reveals the first streamed text while still pending', () {
    expect(
      shouldShowPrivateWaitingIndicator(isPending: true, text: '阿月看一下...'),
      isTrue,
    );
    expect(
      shouldShowPrivateWaitingIndicator(isPending: true, text: '先'),
      isFalse,
    );
    expect(
      shouldShowPrivateWaitingIndicator(isPending: false, text: '完整回覆'),
      isFalse,
    );
  });

  test(
    'private Ayue reveals real tool work without the anti-flicker delay',
    () {
      expect(shouldRevealPrivateProgressImmediately('tool_started'), isTrue);
      expect(shouldRevealPrivateProgressImmediately('stage'), isFalse);
      expect(shouldRevealPrivateProgressImmediately('run_started'), isFalse);
    },
  );

  test('private tool progress stays visible long enough to read', () {
    expect(
      remainingPrivateToolProgressVisibility(const Duration(milliseconds: 200)),
      const Duration(milliseconds: 1000),
    );
    expect(
      remainingPrivateToolProgressVisibility(
        const Duration(milliseconds: 1400),
      ),
      Duration.zero,
    );
  });

  test('relationship memory entry accepts only safe presentation fields', () {
    final entry = normalizePrivateRelationshipMemoryEntry({
      'kind': 'relationship_memory_entry',
      'title': '關於小晴，我記得這些',
      'summary': '你可以查看、修改或撤銷。',
      'label': '看看記憶',
      'placement': 'before_reply',
      'other_user_id': 'must-not-be-used',
    });

    expect(entry?['title'], '關於小晴，我記得這些');
    expect(entry?['placement'], 'before_reply');
    expect(entry, isNot(contains('other_user_id')));
    expect(
      normalizePrivateRelationshipMemoryEntry({
        'kind': 'relationship_memory_entry',
        'title': '記憶',
        'summary': '看看內容',
        'label': '開啟',
        'placement': 'somewhere_else',
      }),
      isNull,
    );
  });
}
