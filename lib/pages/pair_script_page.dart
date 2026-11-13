import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/cache/app_cache.dart';
import '../services/pair_script/pair_script_history.dart';
import '../services/pair_script/pair_script_preferences.dart';
import '../theme/app_typography.dart';
import '../widgets/custom_widgets.dart';

class PairScriptPage extends StatefulWidget {
  final String currentUserId;
  final String otherUserId;
  final String otherUserName;
  final String roomId;
  final Future<int> Function() clearServerHistory;

  const PairScriptPage({
    super.key,
    required this.currentUserId,
    required this.otherUserId,
    required this.otherUserName,
    required this.roomId,
    required this.clearServerHistory,
  });

  @override
  State<PairScriptPage> createState() => _PairScriptPageState();
}

class _StepDraft {
  static int _uidCounter = 0;

  final String uid;
  final TextEditingController reply;
  final TextEditingController warningText;
  final TextEditingController blockText;
  final TextEditingController blockSeconds;
  PairScriptWarningLevel level;
  bool blockEnabled;

  _StepDraft({
    required String replyText,
    required this.level,
    required String warning,
    required int seconds,
    required String block,
    required this.blockEnabled,
  }) : uid = 'pair-script-step-${_uidCounter++}',
       reply = TextEditingController(text: replyText),
       warningText = TextEditingController(text: warning),
       blockText = TextEditingController(text: block),
       blockSeconds = TextEditingController(text: '$seconds');

  int get parsedBlockSeconds {
    final value = int.tryParse(blockSeconds.text.trim()) ?? 0;
    return value.clamp(0, kPairScriptMaxBlockSeconds);
  }

  void dispose() {
    reply.dispose();
    warningText.dispose();
    blockText.dispose();
    blockSeconds.dispose();
  }
}

class _PairScriptPageState extends State<PairScriptPage> {
  bool _loaded = false;
  bool _saving = false;
  bool _clearing = false;
  bool _enabled = false;
  int _progress = 0;
  List<PairScriptStep> _steps = const <PairScriptStep>[];
  final List<_StepDraft> _drafts = <_StepDraft>[];

  String get _roomKey => PairScriptPreferences.roomKey(
    userId: widget.currentUserId,
    otherUserId: widget.otherUserId,
  );

  bool _draftIncluded(_StepDraft draft) =>
      draft.reply.text.trim().isNotEmpty || draft.level.allowsEmptyReply;

  bool get _hasSteps => _drafts.any(_draftIncluded);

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
    super.dispose();
  }

  Future<void> _restore() async {
    final preferences = PairScriptPreferences.instance;
    await preferences.load();
    final state = preferences.stateFor(_roomKey);
    _enabled = state.enabled;
    _progress = state.progress;
    _steps = state.steps;
    _drafts
      ..clear()
      ..addAll(<_StepDraft>[
        for (final step in state.steps)
          _StepDraft(
            replyText: step.replyText,
            level: step.warningLevel,
            warning: step.warningText,
            seconds: step.effectiveBlockSeconds > 0
                ? step.effectiveBlockSeconds
                : kPairScriptDefaultBlockSeconds,
            block: step.blockText,
            blockEnabled:
                step.warningLevel == PairScriptWarningLevel.restricted ||
                step.warningLevel == PairScriptWarningLevel.blocked ||
                step.blockSeconds > 0,
          ),
      ]);
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_enabled && !_hasSteps) {
      _toast('請先新增至少一個步驟，才能啟用腳本。');
      return;
    }
    setState(() => _saving = true);
    try {
      final steps = <PairScriptStep>[
        for (final draft in _drafts)
          if (_draftIncluded(draft))
            PairScriptStep(
              replyText: draft.reply.text.trim(),
              warningLevel: draft.level,
              warningText: draft.warningText.text,
              blockSeconds: draft.level == PairScriptWarningLevel.restricted
                  ? kPairScriptDefaultBlockSeconds
                  : draft.level == PairScriptWarningLevel.blocked
                  ? (draft.parsedBlockSeconds > 0
                        ? draft.parsedBlockSeconds
                        : kPairScriptDefaultBlockSeconds)
                  : draft.blockEnabled
                  ? (draft.parsedBlockSeconds > 0
                        ? draft.parsedBlockSeconds
                        : kPairScriptDefaultBlockSeconds)
                  : 0,
              blockText: draft.blockText.text,
            ),
      ];
      final preferences = PairScriptPreferences.instance;
      await preferences.setSteps(_roomKey, steps);
      await preferences.setEnabled(_roomKey, _enabled);
      final state = preferences.stateFor(_roomKey);
      if (!mounted) return;
      setState(() {
        _enabled = state.enabled;
        _progress = state.progress;
        _steps = state.steps;
      });
      _toast('配對腳本已儲存。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _addStep() {
    if (_drafts.length >= PairScriptPreferences.maxSteps) return;
    setState(() {
      _drafts.add(
        _StepDraft(
          replyText: '',
          level: PairScriptWarningLevel.none,
          warning: '',
          seconds: kPairScriptDefaultBlockSeconds,
          block: '',
          blockEnabled: false,
        ),
      );
    });
  }

  void _removeStep(int index) {
    if (index < 0 || index >= _drafts.length) return;
    setState(() => _drafts.removeAt(index).dispose());
  }

  Future<void> _resetProgress() async {
    await PairScriptPreferences.instance.resetProgress(_roomKey);
    if (!mounted) return;
    setState(() => _progress = 0);
    _toast('腳本進度已重設。');
  }

  Future<void> _clearHistory() async {
    if (_clearing) return;
    if (AppSession.instance.readOnly) {
      _toast('離線模式無法清除伺服器聊天。');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除配對聊天紀錄'),
        content: Text(
          '確定要清除與 ${widget.otherUserName} 的伺服器聊天與本機腳本訊息嗎？'
          '進度會歸零，腳本設定會保留。',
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
      await widget.clearServerHistory();
      await PairScriptHistory.instance.clear(roomKeyValue: _roomKey);
      final preferences = PairScriptPreferences.instance;
      await preferences.resetProgress(_roomKey);
      await preferences.clearBlockedUntil(_roomKey);
      await AppCache.instance.remove(
        widget.currentUserId,
        'messages',
        'pair:${widget.roomId}',
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
      appBar: AppBar(title: const Text('配對腳本')),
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
                _sectionSteps(context),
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
      title: '與 ${widget.otherUserName} 的配對腳本',
      child: Text(
        '只在單單學長的配對聊天室生效。你送出的每一則訊息都會依序觸發下一個腳本步驟，'
        '全程不呼叫真實 API，也不會通知對方。',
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
          title: Text('啟用配對腳本', style: _titleStyle(context)),
          subtitle: Text(
            _hasSteps ? '開啟後，下一則送出的訊息會從目前進度開始演出。' : '請先新增至少一個步驟，才能啟用腳本。',
            style: _subtleStyle(context),
          ),
          onChanged: (value) {
            if (value && !_hasSteps) {
              _toast('請先新增至少一個步驟。');
              return;
            }
            setState(() => _enabled = value);
          },
        ),
      ),
    );
  }

  Widget _sectionProgress(BuildContext context) {
    final count = _steps.length;
    final progress = _progress.clamp(0, count);
    final finished = count > 0 && progress >= count;
    final next = progress < count ? _steps[progress] : null;
    return _section(
      context,
      title: '腳本進度',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            count == 0
                ? '尚未設定步驟。'
                : finished
                ? '已演完全部 $count 個步驟，之後會回到一般聊天。'
                : progress == 0
                ? '尚未開始（下一步：第 1 步）。'
                : '已演出 $progress / $count 步（下一步：第 ${progress + 1} 步）。',
            style: _titleStyle(context),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: count == 0 ? 0 : progress / count,
              minHeight: 6,
              backgroundColor: DreamyColors.textPrimaryColor(
                context,
              ).withValues(alpha: 0.10),
              color: DreamyColors.brand(context),
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DreamyColors.brand(context).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '第 ${progress + 1} 步：'
                '${next.replyText.trim().isEmpty ? '（沒有回覆）' : next.replyText}',
                style: _subtleStyle(context),
              ),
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

  Widget _sectionSteps(BuildContext context) {
    return _section(
      context,
      title: '腳本步驟（有回覆時 3 秒後演出，警告／封鎖再延後 3 秒）',
      child: Column(
        children: [
          ReorderableListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            proxyDecorator: _proxyDecorator,
            itemCount: _drafts.length,
            onReorderItem: (oldIndex, newIndex) => setState(() {
              final item = _drafts.removeAt(oldIndex);
              _drafts.insert(newIndex, item);
            }),
            itemBuilder: (context, index) {
              final draft = _drafts[index];
              return Padding(
                key: ValueKey<String>(draft.uid),
                padding: const EdgeInsets.only(bottom: 8),
                child: _stepEditor(context, draft, index),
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
            onPressed: _drafts.length >= PairScriptPreferences.maxSteps
                ? null
                : _addStep,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text('新增一步（最多 ${PairScriptPreferences.maxSteps} 步）'),
          ),
        ],
      ),
    );
  }

  Widget _stepEditor(BuildContext context, _StepDraft draft, int index) {
    final border = DreamyColors.textPrimaryColor(
      context,
    ).withValues(alpha: 0.10);
    final showWarning = draft.level != PairScriptWarningLevel.none;
    final showSeconds =
        draft.level == PairScriptWarningLevel.blocked ||
        (draft.level != PairScriptWarningLevel.restricted &&
            draft.blockEnabled);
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
              Text('第 ${index + 1} 步', style: _titleStyle(context)),
              const Spacer(),
              IconButton(
                tooltip: '刪除',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: () => _removeStep(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
          AnimatedInputField(
            controller: draft.reply,
            label: draft.level.allowsEmptyReply ? '對方的回覆（可留空，代表沒有回覆）' : '對方的回覆',
            prefixIcon: Icons.chat_bubble_outline_rounded,
            maxLines: 3,
            maxLength: PairScriptPreferences.maxReplyCharacters,
            counterText: '',
          ),
          if (draft.level.allowsEmptyReply) ...[
            const SizedBox(height: 4),
            Text('留空時只會送出你的訊息，不會出現對方的回覆。', style: _subtleStyle(context)),
          ],
          const SizedBox(height: 8),
          OtterDropdownField<PairScriptWarningLevel>(
            labelText: '警告等級',
            prefixIcon: Icons.shield_outlined,
            value: draft.level,
            isExpanded: true,
            items: [
              for (final level in PairScriptWarningLevel.values)
                DropdownMenuItem<PairScriptWarningLevel>(
                  value: level,
                  child: Text(level.label),
                ),
            ],
            onChanged: (level) {
              if (level == null) return;
              setState(() {
                draft.level = level;
                if (level == PairScriptWarningLevel.restricted ||
                    level == PairScriptWarningLevel.blocked) {
                  draft.blockEnabled = true;
                }
              });
            },
          ),
          if (showWarning) ...[
            const SizedBox(height: 8),
            AnimatedInputField(
              controller: draft.warningText,
              label: '警告文案（留空使用預設）',
              hint: draft.level == PairScriptWarningLevel.restricted
                  ? kPairScriptRestrictedBody
                  : kPairScriptWarningDefaultText,
              prefixIcon: Icons.edit_note_outlined,
              maxLines: 3,
              maxLength: PairScriptPreferences.maxWarningCharacters,
              counterText: '',
            ),
          ],
          if (draft.level == PairScriptWarningLevel.restricted) ...[
            const SizedBox(height: 8),
            Text('正式警告固定 60 秒冷卻。', style: _subtleStyle(context)),
          ],
          if (draft.level == PairScriptWarningLevel.warning ||
              draft.level == PairScriptWarningLevel.none) ...[
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: draft.blockEnabled,
                activeThumbColor: DreamyColors.brand(context),
                title: Text(
                  draft.level == PairScriptWarningLevel.warning
                      ? '警告後封鎖輸入'
                      : '回覆後封鎖輸入',
                  style: _titleStyle(context),
                ),
                onChanged: (value) {
                  setState(() {
                    draft.blockEnabled = value;
                    if (value && draft.parsedBlockSeconds <= 0) {
                      draft.blockSeconds.text =
                          '$kPairScriptDefaultBlockSeconds';
                    }
                  });
                },
              ),
            ),
          ],
          if (showSeconds) ...[
            const SizedBox(height: 8),
            AnimatedInputField(
              controller: draft.blockSeconds,
              label: '封鎖秒數（預設 $kPairScriptDefaultBlockSeconds）',
              prefixIcon: Icons.timer_outlined,
              keyboardType: TextInputType.number,
              maxLength: 4,
              counterText: '',
            ),
          ],
          if (draft.level == PairScriptWarningLevel.blocked ||
              (draft.level != PairScriptWarningLevel.restricted &&
                  draft.blockEnabled)) ...[
            const SizedBox(height: 8),
            AnimatedInputField(
              controller: draft.blockText,
              label: '封鎖提示文案（留空使用預設）',
              hint: kPairScriptBlockedBody,
              prefixIcon: Icons.lock_outline_rounded,
              maxLines: 3,
              maxLength: PairScriptPreferences.maxWarningCharacters,
              counterText: '',
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionDanger(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return _section(
      context,
      title: '清除配對聊天紀錄',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '會刪除這個聊天室在伺服器上的所有訊息，以及本機的腳本訊息。'
            '進度會歸零，腳本設定維持目前狀態。',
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
              label: Text(_clearing ? '清除中...' : '清除配對聊天紀錄'),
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
