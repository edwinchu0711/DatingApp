import 'package:dating_app/pages/mediator_private_chat_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'date coordination quick action explicitly asks to contact the partner',
    () {
      expect(kMediatorDateCoordinationQuickAction, '幫我問對方要不要一起安排約會');
    },
  );
}
