import 'package:flutter/foundation.dart';

String? appVoiceVisibleChoiceAction(String value) {
  final compact = value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');
  if (RegExp(
    r'^(確認|確定|同意|好|好的|可以|沒問題|就這樣|'
    r'幫我確認|請確認|確認吧|好啊|好喔|好哦|行|來吧|開始|開始吧|'
    r'可以開始|可以開始吧|可以開始了|幫我開始|請開始|直接開始|'
    r'那就開始|那就開始吧|'
    r'我們開始吧|那我們開始吧|好那開始吧|好那我們開始吧|'
    r'重新開始|重新開始探索|開始探索|'
    r'繼續|繼續吧|繼續探索|ok|okay|confirm|confirmed|yes|start|goahead|begin|proceed)$',
    caseSensitive: false,
  ).hasMatch(compact)) {
    return 'confirm';
  }
  if (RegExp(
    r'^(取消|不要|不用|不同意|算了|先不要|幫我取消|取消吧|'
    r'這次先不用|這次不用|先不用|'
    r'cancel|cancelled|no)$',
    caseSensitive: false,
  ).hasMatch(compact)) {
    return 'cancel';
  }
  if (RegExp(
    r'^(?:嗯+|好(?:的|啊)?|那(?:就)?|我們|請|麻煩(?:你)?|幫我)*'
    r'(?:可以|直接)?(?:確認|確定|同意|開始(?:個性探索|性格探索|探索)?|'
    r'重新開始(?:探索)?|繼續(?:探索)?|套用(?:探索結果|結果)?|儲存|就這樣)'
    r'(?:吧|啊|喔|哦|囉|了)*$',
  ).hasMatch(compact)) {
    return 'confirm';
  }
  if (RegExp(
    r'^(?:嗯+|那(?:就)?|請|麻煩(?:你)?|幫我|先)*'
    r'(?:取消|不要(?:開始|套用|儲存)?|不用(?:開始|套用|儲存)?|不同意|算了)'
    r'(?:吧|啊|喔|哦|囉|了)*$',
  ).hasMatch(compact)) {
    return 'cancel';
  }
  return null;
}

enum AppVoiceVisibleChoiceStatus { activated, none, ambiguous, busy, failed }

class AppVoiceVisibleChoiceResult {
  const AppVoiceVisibleChoiceResult(this.status, this.message);

  final AppVoiceVisibleChoiceStatus status;
  final String message;

  bool get activated => status == AppVoiceVisibleChoiceStatus.activated;
}

class AppVoiceVisibleChoiceRegistry extends ChangeNotifier {
  AppVoiceVisibleChoiceRegistry._();

  static final AppVoiceVisibleChoiceRegistry instance =
      AppVoiceVisibleChoiceRegistry._();

  final Map<Object, _VisibleChoiceEntry> _entries =
      <Object, _VisibleChoiceEntry>{};
  final Set<Object> _busy = <Object>{};

  List<_VisibleChoiceEntry> get _actionableEntries => _entries.values
      .where(
        (entry) =>
            !_busy.contains(entry.owner) &&
            entry.isCurrentRoute() &&
            entry.isAvailable(),
      )
      .toList(growable: false);

  int get actionableCount => _actionableEntries.length;
  bool get hasActionableChoice => actionableCount > 0;

  List<Map<String, dynamic>> get screenControls => [
    for (final entry
        in _entries.values.where((e) => e.isCurrentRoute()).take(4))
      {
        'kind': 'confirmation',
        'title': entry.title,
        'confirm_label': entry.confirmLabel,
        'cancel_label': entry.cancelLabel,
        'enabled': !_busy.contains(entry.owner) && entry.isAvailable(),
        'visible': entry.isVisible(),
      },
  ];

  void register(
    Object owner, {
    required String choiceId,
    String title = '目前待確認操作',
    String confirmLabel = '確認',
    String cancelLabel = '取消',
    required bool Function() isCurrentRoute,
    required bool Function() isVisible,
    required bool Function() isAvailable,
    required Future<void> Function(String choiceId, String action) onSelected,
  }) {
    _entries.remove(owner);
    _entries[owner] = _VisibleChoiceEntry(
      owner: owner,
      choiceId: choiceId,
      title: title,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      isCurrentRoute: isCurrentRoute,
      isVisible: isVisible,
      isAvailable: isAvailable,
      onSelected: onSelected,
    );
    notifyListeners();
  }

  void unregister(Object owner) {
    final removedEntry = _entries.remove(owner) != null;
    final removedBusy = _busy.remove(owner);
    if (removedEntry || removedBusy) notifyListeners();
  }

  Future<AppVoiceVisibleChoiceResult> activate(String action) async {
    if (action != 'confirm' && action != 'cancel') {
      return const AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.failed,
        '不支援這個按鈕動作。',
      );
    }
    final active = _actionableEntries;
    if (active.isEmpty) {
      return const AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.none,
        '目前畫面沒有等待操作的確認按鈕。',
      );
    }
    final visible = active.where((entry) => entry.isVisible()).toList();
    final candidates = visible.isNotEmpty ? visible : active;
    if (candidates.length != 1) {
      return const AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.ambiguous,
        '目前有多個等待確認的按鈕，請先指定要處理哪一則。',
      );
    }
    final selected = candidates.single;
    if (!_busy.add(selected.owner)) {
      return const AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.busy,
        '這個確認按鈕正在處理中。',
      );
    }
    notifyListeners();
    try {
      await selected.onSelected(selected.choiceId, action);
      _entries.remove(selected.owner);
      notifyListeners();
      return AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.activated,
        action == 'confirm' ? '已按下確認。' : '已按下取消。',
      );
    } catch (_) {
      return const AppVoiceVisibleChoiceResult(
        AppVoiceVisibleChoiceStatus.failed,
        '按鈕操作沒有完成，請查看畫面後再試一次。',
      );
    } finally {
      if (_busy.remove(selected.owner)) notifyListeners();
    }
  }
}

class _VisibleChoiceEntry {
  const _VisibleChoiceEntry({
    required this.owner,
    required this.choiceId,
    required this.title,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.isCurrentRoute,
    required this.isVisible,
    required this.isAvailable,
    required this.onSelected,
  });

  final Object owner;
  final String choiceId;
  final String title, confirmLabel, cancelLabel;
  final bool Function() isCurrentRoute;
  final bool Function() isVisible;
  final bool Function() isAvailable;
  final Future<void> Function(String choiceId, String action) onSelected;
}
