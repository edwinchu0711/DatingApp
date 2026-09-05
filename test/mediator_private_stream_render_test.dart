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
}
