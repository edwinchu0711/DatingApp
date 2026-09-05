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

  test('every non-blocking sender banner is dismissible in the chat room', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final methodStart = source.indexOf('Widget _buildBottomInputArea()');
    final methodEnd = source.indexOf(
      '\n  @override\n  void dispose()',
      methodStart,
    );
    expect(methodStart, greaterThan(0));
    expect(methodEnd, greaterThan(methodStart));

    final methodSource = source.substring(methodStart, methodEnd);
    expect(methodSource, contains('onDismiss: ()'));
    expect(methodSource, contains('_senderBannerDirective = null'));
    expect(methodSource, isNot(contains('sanctionExempted ?')));
  });

  test('cached history cannot make an old safety card look newly arrived', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final snapshotStart = source.indexOf('void applyRoomSnapshot(');
    final snapshotEnd = source.indexOf(
      '\n  @override\n  Future<void> refreshCachedRoom()',
      snapshotStart,
    );
    final loadStart = source.indexOf('Future<void> _loadMessages() async');
    final loadEnd = source.indexOf(
      '\n  Future<void> _prefetchRemoteImages(',
      loadStart,
    );

    expect(snapshotStart, greaterThan(0));
    expect(snapshotEnd, greaterThan(snapshotStart));
    expect(loadStart, greaterThan(0));
    expect(loadEnd, greaterThan(loadStart));
    expect(
      source.substring(snapshotStart, snapshotEnd),
      isNot(contains('_receiverInterventions.ingest(')),
    );
    final loadSource = source.substring(loadStart, loadEnd);
    expect(loadSource, contains('final firstLiveHistory ='));
    expect(loadSource, contains('firstLiveHistory ? null'));
  });

  test('web image picker is opened from the original click handler', () {
    final source = File('lib/pages/chat_room_page.dart').readAsStringSync();
    final methodStart = source.indexOf('void _toggleImagePicker()');
    final methodEnd = source.indexOf(
      '\n  Future<void> _onImagePickedFromInline(',
      methodStart,
    );
    final methodSource = source.substring(methodStart, methodEnd);

    expect(methodSource, contains('if (kIsWeb)'));
    expect(methodSource, contains('unawaited(_pickWebImage())'));
    expect(methodSource, contains('ChatImagePickerSheet.pick(context)'));
  });
}
