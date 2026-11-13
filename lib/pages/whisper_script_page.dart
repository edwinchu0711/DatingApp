import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/app_voice/ayue_whisper_script_history.dart';
import '../services/app_voice/ayue_whisper_script_preferences.dart';
import '../services/cache/app_cache.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/app_typography.dart';
import '../widgets/custom_widgets.dart';

class WhisperScriptPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;

  const WhisperScriptPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
  });

  @override
  State<WhisperScriptPage> createState() => _WhisperScriptPageState();
}

class _LineDraft {
  static int _uidCounter = 0;

  final String uid;
  final TextEditingController text;

  _LineDraft({required this.text}) : uid = 'whisper-line-${_uidCounter++}';

  void dispose() {
    text.dispose();
  }
}

class _WhisperScriptPageState extends State<WhisperScriptPage> {
  bool _enabled = false;
  bool _loaded = false;
  bool _saving = false;
  bool _clearing = false;
  int _progress = 0;
  final List<_LineDraft> _drafts = <_LineDraft>[];
  late final MatchmakingApiService _matchmakingService =
      MatchmakingApiService();

  String get _roomKey => AyueWhisperScriptPreferences.roomKey(
    userId: widget.currentUserId,
    otherUserId: widget.otherUserId,
  );

  bool get _hasLines =>
      _drafts.any((draft) => draft.text.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    _matchmakingService.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final preferences = AyueWhisperScriptPreferences.instance;
    await preferences.load();
    final state = preferences.stateFor(_roomKey);
    _enabled = state.enabled;
    _progress = state.progress;
    _drafts
      ..clear()
      ..addAll(<_LineDraft>[
        for (final line in state.lines)
          _LineDraft(text: TextEditingController(text: line)),
      ]);
    if (mounted) {
      setState(() => _loaded = true);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_enabled && !_hasLines) {
      _toast('請先新增至少一句台詞，才能開啟腳本模式。');
      return;
    }
    setState(() => _saving = true);
    try {
      final preferences = AyueWhisperScriptPreferences.instance;
      await preferences.setLines(_roomKey, <String>[
        for (final draft in _drafts) draft.text.text,
      ]);
      await preferences.setEnabled(_roomKey, _enabled);
      final state = preferences.stateFor(_roomKey);
      if (!mounted) return;
      setState(() {
        _enabled = state.enabled;
        _progress = state.progress;
      });
      _toast('悄悄話腳本已儲存。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _addLine() {
    if (_drafts.length >= AyueWhisperScriptPreferences.maxLines) return;
    setState(() {
      _drafts.add(_LineDraft(text: TextEditingController()));
    });
  }

  void _removeLine(int index) {
    if (index < 0 || index >= _drafts.length) return;
    setState(() => _drafts.removeAt(index).dispose());
  }

  Future<void> _resetProgress() async {
    await AyueWhisperScriptPreferences.instance.resetProgress(_roomKey);
    if (!mounted) return;
    setState(() => _progress = 0);
    _toast('腳本進度已重設。');
  }

  Future<void> _clearHistory() async {
    if (_clearing) return;
    if (AppSession.instance.readOnly) {
      _toast('離線模式無法清除伺服器歷史。');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除悄悄話歷史紀錄'),
        content: Text(
          '確定要清除與 ${widget.otherUserName} 的所有悄悄話紀錄嗎？'
          '伺服器歷史與本機腳本訊息都會刪除，進度歸零，腳本模式維持不變。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await _matchmakingService.clearMediatorPrivateMessages(
        userId: widget.currentUserId,
        otherId: widget.otherUserId,
      );
      await AyueWhisperScriptHistory.instance.clear(roomKeyValue: _roomKey);
      await AyueWhisperScriptPreferences.instance.resetProgress(_roomKey);
      await AppCache.instance.remove(
        widget.currentUserId,
        'messages',
        'private:${widget.otherUserId}',
      );
      if (!mounted) return;
      setState(() => _progress = 0);
      _toast('悄悄話歷史紀錄已清除。');
    } catch (error) {
      if (!mounted) return;
      _toast('清除失敗：$error');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('悄悄話腳本')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              children: [
                _sectionIntro(context),
                const SizedBox(height: 12),
                _sectionSwitch(context),
                const SizedBox(height: 12),
                _sectionProgress(context),
                const SizedBox(height: 12),
                _sectionLines(context),
                const SizedBox(height: 12),
                _sectionDanger(context),
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: DreamyColors.brand(context),
                      textStyle: const TextStyle(fontSize: AppFontSize.medium),
                    ),
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? '儲存中...' : '儲存'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '腳本只留在這台裝置，不會同步到伺服器，也不會讓對方看到。',
                  textAlign: TextAlign.center,
                  style: _subtleStyle(context),
                ),
              ],
            ),
    );
  }

  Widget _sectionIntro(BuildContext context) {
    return _section(
      context,
      title: '與 ${widget.otherUserName} 的悄悄話',
      child: Text(
        '開啟後，你在這個聊天室送出的每一則訊息，阿月都會照劇本回覆下一句；'
        '全程不呼叫真實 AI，也不會扣額度。',
        style: _subtleStyle(context),
      ),
    );
  }

  Widget _sectionSwitch(BuildContext context) {
    return _section(
      context,
      child: Material(
        color: Colors.transparent,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _enabled,
          activeThumbColor: DreamyColors.brand(context),
          title: Text('啟用悄悄話腳本', style: _titleStyle(context)),
          subtitle: Text(
            _hasLines ? '開啟後，下一則送出的訊息會從目前進度開始演出。' : '請先新增台詞，才能開啟腳本模式。',
            style: _subtleStyle(context),
          ),
          onChanged: (value) {
            if (value && !_hasLines) {
              _toast('請先新增至少一句台詞。');
              return;
            }
            setState(() => _enabled = value);
          },
        ),
      ),
    );
  }

  Widget _sectionProgress(BuildContext context) {
    final lineCount = _drafts
        .where((draft) => draft.text.text.trim().isNotEmpty)
        .length;
    final progress = _progress.clamp(0, lineCount);
    final finished = lineCount > 0 && progress >= lineCount;
    final nextLine = progress < lineCount
        ? _drafts
              .where((draft) => draft.text.text.trim().isNotEmpty)
              .elementAt(progress)
              .text
              .text
              .trim()
        : null;
    final progressValue = lineCount == 0 ? 0.0 : progress / lineCount;
    return _section(
      context,
      title: '腳本進度',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lineCount == 0
                ? '尚未設定台詞。'
                : finished
                ? '已演完全部 $lineCount 句，停在最後一句。'
                : progress == 0
                ? '尚未開始（下一句：第 1 句）。'
                : '已演出 $progress / $lineCount 句'
                      '（下一句：第 ${progress + 1} 句）。',
            style: _titleStyle(context),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progressValue,
              minHeight: 6,
              backgroundColor: DreamyColors.textPrimaryColor(
                context,
              ).withValues(alpha: 0.10),
              color: DreamyColors.brand(context),
            ),
          ),
          if (nextLine != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DreamyColors.brand(context).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(nextLine, style: _subtleStyle(context)),
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: progress == 0 ? null : _resetProgress,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('重設進度'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLines(BuildContext context) {
    return _section(
      context,
      title: '腳本台詞（每次送出訊息，演出下一句）',
      child: Column(
        children: [
          ReorderableListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            proxyDecorator: _proxyDecorator,
            itemCount: _drafts.length,
            // ignore: deprecated_member_use
            onReorder: (oldIndex, newIndex) => setState(() {
              if (newIndex > oldIndex) newIndex -= 1;
              final item = _drafts.removeAt(oldIndex);
              _drafts.insert(newIndex, item);
            }),
            itemBuilder: (context, index) {
              final draft = _drafts[index];
              return Padding(
                key: ValueKey<String>(draft.uid),
                padding: const EdgeInsets.only(bottom: 8),
                child: _lineEditor(context, draft, index),
              );
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              backgroundColor: DreamyColors.brand(
                context,
              ).withValues(alpha: 0.12),
              side: BorderSide(color: DreamyColors.brand(context)),
              foregroundColor: DreamyColors.brand(context),
              textStyle: const TextStyle(fontSize: AppFontSize.small),
            ),
            onPressed: _drafts.length >= AyueWhisperScriptPreferences.maxLines
                ? null
                : _addLine,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text('新增一句（最多 ${AyueWhisperScriptPreferences.maxLines} 句）'),
          ),
        ],
      ),
    );
  }

  Widget _lineEditor(BuildContext context, _LineDraft draft, int index) {
    final border = DreamyColors.textPrimaryColor(
      context,
    ).withValues(alpha: 0.10);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                key: ValueKey<String>('${draft.uid}-drag'),
                index: index,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(Icons.drag_indicator, size: 18),
                ),
              ),
              Text('第 ${index + 1} 句', style: _titleStyle(context)),
              const Spacer(),
              IconButton(
                tooltip: '刪除',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: () => _removeLine(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
          AnimatedInputField(
            controller: draft.text,
            label: '阿月的台詞',
            prefixIcon: Icons.chat_bubble_outline_rounded,
            maxLines: 3,
            maxLength: AyueWhisperScriptPreferences.maxLineCharacters,
            counterText: '',
          ),
        ],
      ),
    );
  }

  Widget _sectionDanger(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return _section(
      context,
      title: '清除悄悄話歷史紀錄',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '會刪除這個聊天室在伺服器上的所有悄悄話，以及本機的腳本訊息。'
            '進度會歸零，腳本模式維持目前設定。',
            style: _subtleStyle(context),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                foregroundColor: errorColor,
                side: BorderSide(color: errorColor.withValues(alpha: 0.7)),
              ),
              onPressed: _clearing ? null : _clearHistory,
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: Text(_clearing ? '清除中...' : '清除悄悄話歷史紀錄'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        return Material(
          elevation: animation.value > 0 ? 6 : 0,
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(12),
          child: child,
        );
      },
    );
  }

  Widget _section(
    BuildContext context, {
    String? title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DreamyColors.textPrimaryColor(context).withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title, style: _titleStyle(context)),
            const SizedBox(height: 8),
          ],
          child,
        ],
      ),
    );
  }

  TextStyle _titleStyle(BuildContext context) =>
      Theme.of(context).textTheme.titleSmall ?? const TextStyle();

  TextStyle _subtleStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(
        color: DreamyColors.textSubColor(context),
      ) ??
      const TextStyle();
}
