import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chat safety menu uses the shared Otter action menu', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final start = source.indexOf("tooltip: '聊天安全選項'");
    expect(start, greaterThan(0));
    final menuSource = source.substring(start - 120, start + 900);

    expect(menuSource, contains('OtterActionMenu('));
    expect(menuSource, contains("label: '封鎖'"));
    expect(menuSource, contains("label: '檢舉'"));
    expect(menuSource, isNot(contains('PopupMenuButton')));
  });

  test('cooldown test control unlocks before awaiting persistence', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final methodStart = source.indexOf(
      'Future<void> _skipCooldownForTesting() async',
    );
    final methodEnd = source.indexOf(
      '\n  void _toggleImagePicker()',
      methodStart,
    );
    expect(methodStart, greaterThan(0));
    expect(methodEnd, greaterThan(methodStart));

    final methodSource = source.substring(methodStart, methodEnd);
    final immediateUnlock = methodSource.indexOf('_senderCooldown.stop();');
    final persistence = methodSource.indexOf(
      'await RiskTestControls.skipCooldown(',
    );
    final staleStateGuard = methodSource.lastIndexOf('_senderCooldown.stop();');
    expect(immediateUnlock, greaterThan(0));
    expect(persistence, greaterThan(immediateUnlock));
    expect(staleStateGuard, greaterThan(persistence));
  });

  test('sanction-exempted sender banner is dismissible in the chat room', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final methodStart = source.indexOf('Widget _buildBottomInputArea()');
    final methodEnd = source.indexOf(
      '\n  @override\n  void dispose()',
      methodStart,
    );
    expect(methodStart, greaterThan(0));
    expect(methodEnd, greaterThan(methodStart));

    final methodSource = source.substring(methodStart, methodEnd);
    expect(
      methodSource,
      contains('onDismiss: _senderBannerDirective!.sanctionExempted'),
    );
    expect(methodSource, contains('_senderBannerDirective = null'));
  });
}
