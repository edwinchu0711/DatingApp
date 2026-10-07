import 'dart:async';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/memory_cache_events.dart';
import '../services/memory_cache_repository.dart';
import '../services/preference_lifecycle_errors.dart';
import '../services/preference_lifecycle_models.dart';
import 'custom_widgets.dart';

/// One management surface and mutation path, embedded in AyueMemoryPage.
/// Full source/receipts are session-scoped; cached display never authorizes writes.
class PreferenceManagementSection extends StatefulWidget {
  final String userId;
  final AyueV3ApiService api;
  final MemoryCacheRepository repository;
  const PreferenceManagementSection({
    super.key,
    required this.userId,
    required this.api,
    required this.repository,
  });
  @override
  State<PreferenceManagementSection> createState() =>
      PreferenceManagementSectionState();
}

class PreferenceManagementSectionState
    extends State<PreferenceManagementSection> {
  late final AyueV3ApiService _api;
  late final MemoryCacheScope _scope;
  StreamSubscription<MemoryCacheChange>? _subscription;
  PreferenceSource? _source;
  List<AyueProfileMemory> _cachedDisplay = const [];
  PreferencePreview? _preview;
  String? _operationId, _error, _notice;
  bool _busy = false, _editing = false, _fresh = false;
  bool _reading = false, _mutating = false, _reloadRequested = false;
  List<String> _prefers = [], _avoids = [];
  final _consents = List<bool>.filled(5, false);
  bool get _current => mounted && _scope.current;
  bool get _online => AppSession.instance.mode == SessionMode.online;
  bool get _writable =>
      _current &&
      _scope.cacheable &&
      _online &&
      _fresh &&
      !_busy &&
      _operationId == null;

  @override
  void initState() {
    super.initState();
    _api = widget.api;
    _scope = MemoryCacheScope.capture(widget.userId);
    _source = widget.repository.peekPreferenceSource(widget.userId);
    _cachedDisplay = widget.repository.peek(widget.userId).profile ?? const [];
    _subscription = widget.repository.updates.listen(_onChange);
    AppSession.instance.addListener(_sessionChanged);
    unawaited(_load());
  }

  Future<void> refresh() => _load();

  void _onChange(MemoryCacheChange change) {
    if (!_current ||
        change.scope.key != _scope.key ||
        change.kind != MemoryCacheKind.profile) {
      return;
    }
    setState(() {
      _fresh = false;
      _resetReview();
    });
    if (_busy) {
      _reloadRequested = true;
    } else {
      unawaited(_load());
    }
  }

  void _sessionChanged() {
    if (!mounted) return;
    setState(() {
      _fresh = false;
      _resetReview();
      if (!_scope.current) {
        _source = null;
        _cachedDisplay = const [];
        _operationId = null;
        _prefers = [];
        _avoids = [];
        _notice = null;
      }
    });
    if (_scope.current && _online) unawaited(_load());
  }

  void _resetReview() {
    _preview = null;
    _consents.fillRange(0, 5, false);
  }

  void _showFeedback() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && (_error != null || _notice != null)) {
        unawaited(
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 180),
          ),
        );
      }
    });
  }

  void _finishBusy() {
    if (!mounted) return;
    setState(() => _busy = false);
    if (_reloadRequested && _operationId == null && !_reading && !_mutating) {
      _reloadRequested = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (!_current || _operationId != null) return;
    if (!_online) {
      setState(() {
        _fresh = false;
        _busy = false;
      });
      return;
    }
    if (_reading) {
      _reloadRequested = true;
      return;
    }
    _reading = true;
    _reloadRequested = false;
    setState(() {
      _busy = true;
      _fresh = false;
      _error = null;
      _resetReview();
      _editing = false;
    });
    try {
      final source = await widget.repository.loadPreferenceSource(
        widget.userId,
        forceRefresh: true,
        fetch: () => _api.getPreferenceSource(widget.userId),
      );
      if (!_current) return;
      setState(() {
        _source = source;
        _fresh = _online;
        _cachedDisplay = const [];
        _prefers = List.of(source.prefers);
        _avoids = List.of(source.avoids);
      });
    } on MemoryCacheInvalidated {
      if (_current) _reloadRequested = true;
    } catch (e) {
      if (_current) {
        setState(() {
          _fresh = false;
          if (e is AyueV3ApiException && e.statusCode == 401) {
            _source = null;
            _cachedDisplay = const [];
            _prefers = [];
            _avoids = [];
            _error = preferenceErrorMessage(e);
          } else {
            final cached = _source != null || _cachedDisplay.isNotEmpty;
            _error =
                '${cached ? '偏好更新失敗，先顯示上次資料。' : '目前無法讀取你的偏好。'} '
                '${preferenceErrorMessage(e)}';
          }
        });
      }
    } finally {
      _reading = false;
      if (!_mutating) _finishBusy();
    }
  }

  Future<void> _failure(Object error) async {
    if (!_current) return;
    if (error is AyueV3ApiException &&
        error.code == 'preference_bootstrap_disabled') {
      _operationId = null;
      await _load();
      if (_current) setState(() => _error = preferenceErrorMessage(error));
    } else if (stalePreferenceError(error) ||
        error is AyueV3ApiException &&
            error.statusCode == 409 &&
            _operationId == null) {
      _operationId = null;
      await _load();
      if (_current) {
        setState(
          () => _error = _fresh
              ? '偏好已變更或預覽到期，已重新讀取。請再次檢視與確認，未重送原提交。'
              : '偏好已變更，目前尚未取得最新資料。請重新整理後再操作，未重送原提交。',
        );
      }
    } else {
      if (error is AyueV3ApiException &&
          {400, 401, 403, 413, 422}.contains(error.statusCode)) {
        _operationId = null;
        _resetReview();
        if (error.statusCode == 401) {
          _source = null;
          _prefers = [];
          _avoids = [];
        }
      }
      setState(() {
        _fresh = false;
        _error = preferenceErrorMessage(error);
        if (error is AyueV3ApiException && error.statusCode == 401) {
          _source = null;
          _cachedDisplay = const [];
        }
      });
    }
    _showFeedback();
  }

  Future<String?> _textDialog(String title, String initial) =>
      showDialog<String>(
        context: context,
        builder: (_) => _PreferenceTextDialog(title: title, initial: initial),
      );
  bool _fixed(String polarity, String text) => _source!.items.any(
    (e) => e.verified && e.polarity == polarity && e.text == text,
  );
  Future<void> _draftItem(String polarity, {int? index}) async {
    final list = polarity == 'PREFERS' ? _prefers : _avoids;
    final value = await _textDialog(
      index == null ? '新增偏好' : '修改偏好',
      index == null ? '' : list[index],
    );
    if (value == null || !_current || !_writable) return;
    setState(() {
      _resetReview();
      if (index == null) {
        list.add(value);
      } else {
        list[index] = value;
      }
    });
  }

  Future<void> _prepare() async {
    final source = _source;
    if (!_writable || source == null || !source.bootstrapEnabled) return;
    final invalid = PreferenceInput.validateSet(_prefers, _avoids);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _resetReview();
    });
    try {
      final preview = await _api.previewPreferences(
        userId: widget.userId,
        source: source,
        prefers: List.of(_prefers),
        avoids: List.of(_avoids),
      );
      if (!_current) return;
      if (preview.revision != source.revision || preview.expired) {
        throw const AyueV3ApiException('預覽來源已變更。', code: 'stale_preview');
      }
      setState(() => _preview = preview);
    } catch (e) {
      await _failure(e);
    } finally {
      _finishBusy();
    }
  }

  Future<void> _commit() async {
    final preview = _preview;
    if (!_writable || preview == null || !_consents.every((v) => v)) return;
    if (preview.expired) {
      await _failure(
        const AyueV3ApiException('預覽已過期。', code: 'preview_expired'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _operationId = preview.operationId;
    });
    try {
      final outcome = await _api.commitPreferences(
        userId: widget.userId,
        preview: preview,
        consent: PreferenceConsent(
          confirmItems: _consents[0],
          completeSet: _consents[1],
          reviewedPrefers: _consents[2],
          reviewedAvoids: _consents[3],
          retireLegacy: _consents[4],
        ),
      );
      await _outcome(outcome);
    } catch (e) {
      // Unknown outcome retains the operation ID. Never repeat POST /commit.
      await _failure(e);
    } finally {
      _finishBusy();
    }
  }

  Future<void> _outcome(PreferenceOperation outcome) async {
    if (!_current) return;
    if (outcome.pending) {
      setState(() => _notice = '完整集合結果仍在同步。請查詢／完成同步，不要再次提交。');
      return;
    }
    _operationId = null;
    await _load();
    if (_current) {
      setState(
        () => _notice = outcome.committed
            ? '完整偏好已儲存。配對資料仍可在背景準備，不代表儲存失敗。'
            : '此操作未套用或已回復，已重新讀取目前偏好。',
      );
    }
  }

  Future<void> _resolve({bool reconcile = false}) async {
    final id = _operationId;
    if (!_current || id == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _outcome(
        await _api.preferenceOperation(widget.userId, id, reconcile: reconcile),
      );
    } catch (e) {
      await _failure(e);
    } finally {
      _finishBusy();
    }
  }

  Future<void> _mutate(Future<void> Function() action, String notice) async {
    if (!_writable) return;
    setState(() {
      _busy = true;
      _mutating = true;
      _error = null;
      _notice = null;
      _resetReview();
    });
    try {
      await action();
      if (!_current) return;
      _fresh = false;
      await _load();
      if (_current) setState(() => _notice = notice);
    } catch (e) {
      await _failure(e);
    } finally {
      _mutating = false;
      _finishBusy();
      _showFeedback();
    }
  }

  bool _currentItem(PreferenceSourceItem item) =>
      _fresh &&
      _source?.items.any(
            (current) =>
                current.key == item.key &&
                current.text == item.text &&
                current.polarity == item.polarity &&
                current.identityStatus == item.identityStatus,
          ) ==
          true;

  Future<bool> _checkItem(PreferenceSourceItem item) async {
    if (!_current) return false;
    if (!_writable || !_currentItem(item)) {
      await _failure(
        const AyueV3ApiException('', statusCode: 409, code: 'stale_source'),
      );
      return false;
    }
    return true;
  }

  Future<void> _add() async {
    if (!_writable || _source == null) return;
    final value = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PreferenceTextDialog(
        title: '新增偏好',
        initial: '',
        withPolarity: true,
      ),
    );
    if (value == null || !_current || !_writable) return;
    await _mutate(() async {
      await _api.addProfileMemory(
        userId: widget.userId,
        label: value.$1,
        stance: value.$2,
        requestId: 'preference-ui-${DateTime.now().microsecondsSinceEpoch}',
      );
    }, '偏好已儲存。配對資料會在背景準備，不影響已儲存的結果。');
  }

  Future<void> _edit(PreferenceSourceItem item) async {
    if (!_writable || !item.verified || !item.actionable) return;
    final value = await _textDialog('修改偏好', item.text);
    if (value == null || value == item.text || !await _checkItem(item)) return;
    await _mutate(
      () => _api.correctProfileMemory(
        userId: widget.userId,
        key: item.key!,
        value: value,
      ),
      '修改已儲存。配對資料會在背景更新。',
    );
  }

  Future<void> _delete(PreferenceSourceItem item) async {
    if (!_writable || !item.actionable) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除這項偏好？'),
        content: const Text('阿月將不再使用你的這項偏好，不影響其他人，也不刪除原本的聊天。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('刪除我的偏好'),
          ),
        ],
      ),
    );
    if (confirmed != true || !await _checkItem(item)) return;
    await _mutate(
      () => _api.disableProfileMemory(userId: widget.userId, key: item.key!),
      '已刪除你的偏好，不影響其他人或原本的聊天。',
    );
  }

  Widget _section(String title, List<String> values) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (values.isEmpty) const Text('目前沒有記錄。'),
        for (final text in values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SelectableText(text),
          ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _draftSection(String title, String polarity, List<String> values) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          if (values.isEmpty) const Text('目前列表為空；提交前仍須明確確認這個方向的完整性。'),
          for (var i = 0; i < values.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SelectableText(values[i]),
                    if (_fixed(polarity, values[i]))
                      const Text('已驗證的偏好須保留；請使用逐筆修改／刪除。')
                    else
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: _writable
                                ? () => _draftItem(polarity, index: i)
                                : null,
                            child: const Text('修改這筆'),
                          ),
                          TextButton(
                            onPressed: _writable
                                ? () => setState(() {
                                    values.removeAt(i);
                                    _resetReview();
                                  })
                                : null,
                            child: const Text('從完整集合移除'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          TextButton(
            onPressed: _writable ? () => _draftItem(polarity) : null,
            child: Text('新增到$title'),
          ),
        ],
      );
  Widget _review(PreferencePreview preview) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('確認變更', style: Theme.of(context).textTheme.titleLarge),
          const Text('請逐筆檢視以下完整內容；此刻尚未儲存。'),
          _section('確認後的喜好', preview.prefers),
          _section('確認後的不喜歡', preview.avoids),
          Text('將更新你的 ${preview.retiredAssociations} 筆舊偏好，不影響其他人。'),
          for (var i = 0; i < 5; i++)
            CheckboxListTile(
              value: _consents[i],
              onChanged: _writable
                  ? (v) => setState(() => _consents[i] = v == true)
                  : null,
              title: Text(
                const [
                  '我已檢視並確認上述每筆文字',
                  '我確認這是完整偏好集合',
                  '我已確認完整的喜好列表',
                  '我已確認完整的不喜歡列表（包含明確沒有）',
                  '我同意用確認後的內容取代自己的舊偏好',
                ][i],
              ),
            ),
          FilledButton(
            onPressed: _writable && _consents.every((v) => v) ? _commit : null,
            child: const Text('確認完整集合並儲存'),
          ),
        ],
      ),
    ),
  );
  Widget _card(PreferenceSourceItem item, int index) {
    final positive = item.polarity == 'PREFERS';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: 18,
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              positive ? Icons.favorite_border : Icons.block_outlined,
              color: positive
                  ? DreamyColors.brand(context)
                  : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    positive ? '喜歡' : '不喜歡／避免',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  SelectableText(item.text),
                  if (!item.actionable) const Text('這項偏好目前僅供檢視，請重新整理或確認完整內容。'),
                ],
              ),
            ),
            PopupMenuButton<String>(
              key: ValueKey('preference-menu-$index'),
              tooltip: '偏好操作',
              enabled: _writable && item.actionable,
              onSelected: (action) {
                if (action == 'edit') {
                  unawaited(_edit(item));
                }
                if (action == 'delete') {
                  unawaited(_delete(item));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  enabled: item.verified,
                  child: const Text('編輯'),
                ),
                const PopupMenuItem(value: 'delete', child: Text('刪除')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope.current) return const SizedBox.shrink();
    final source = _source;
    final sourceItems =
        source?.items ??
        [
          // Display-only fallback for a pre-existing cache, no action reference.
          for (final memory in _cachedDisplay)
            PreferenceSourceItem(
              text: memory.label,
              polarity: {'avoid', 'dislike'}.contains(memory.stance)
                  ? 'AVOIDS'
                  : 'PREFERS',
              identityStatus: memory.identityStatus ?? 'unverified_cache',
            ),
        ];
    // Presentation grouping only: retain each exact server-owned reference.
    final items = [
      ...sourceItems.where((item) => item.polarity == 'PREFERS'),
      ...sourceItems.where((item) => item.polarity == 'AVOIDS'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy)
          const LinearProgressIndicator(key: Key('preference-progress')),
        if (!_online) const Text('目前離線，先顯示此裝置上的偏好；重新連線後才能修改。'),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _error!,
              key: const Key('preference-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_notice!, key: const Key('preference-notice')),
          ),
        if (_operationId != null) ...[
          const Text('正在確認儲存結果，不會重複提交。'),
          OutlinedButton(
            onPressed: _online && !_busy ? () => _resolve() : null,
            child: const Text('查詢處理狀態'),
          ),
          OutlinedButton(
            onPressed: _online && !_busy
                ? () => _resolve(reconcile: true)
                : null,
            child: const Text('完成資料同步'),
          ),
        ],
        if (source?.confirmationRequired == true) ...[
          Text('需要本人確認完整偏好', style: Theme.of(context).textTheme.titleMedium),
          const Text('請檢視所有喜歡與不喜歡的內容。你仍可搜尋；未經你確認，不會更新舊記錄。'),
          if (!source!.bootstrapEnabled) const Text('目前尚未開放完整偏好確認，先供你檢視。'),
          if (_editing) ...[
            _draftSection('喜好', 'PREFERS', _prefers),
            _draftSection('不喜歡', 'AVOIDS', _avoids),
          ] else ...[
            if (source.prefers.isEmpty) const Text('目前記錄的喜好：沒有記錄。'),
            if (source.avoids.isEmpty) const Text('目前記錄的不喜歡：沒有記錄。'),
          ],
          TextButton(
            onPressed: _writable
                ? () => setState(() {
                    _editing = !_editing;
                    _resetReview();
                  })
                : null,
            child: Text(_editing ? '結束修改' : '修改完整集合'),
          ),
          FilledButton(
            onPressed: _writable && source.bootstrapEnabled ? _prepare : null,
            child: const Text('確認這是完整偏好 — 檢視變更'),
          ),
        ],
        if (!_editing) ...[
          for (var i = 0; i < items.length; i++) _card(items[i], i),
          if (source?.empty == true) const Text('還沒有偏好，可以直接新增第一筆。'),
        ],
        if (_preview != null) _review(_preview!),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('add-preference'),
          onPressed: _writable && !_editing ? _add : null,
          icon: const Icon(Icons.add),
          label: const Text('新增偏好'),
        ),
        if (_error != null)
          TextButton(
            onPressed: _online && !_busy && _operationId == null ? _load : null,
            child: const Text('重新讀取偏好'),
          ),
      ],
    );
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_sessionChanged);
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

class _PreferenceTextDialog extends StatefulWidget {
  final String title, initial;
  final bool withPolarity;
  const _PreferenceTextDialog({
    required this.title,
    required this.initial,
    this.withPolarity = false,
  });
  @override
  State<_PreferenceTextDialog> createState() => _PreferenceTextDialogState();
}

class _PreferenceTextDialogState extends State<_PreferenceTextDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  final _form = GlobalKey<FormState>();
  String? _stance;

  InputDecoration _textDecoration(BuildContext context) {
    final theme = Theme.of(context).inputDecorationTheme;
    // A theme's pill radius becomes an ellipse as multiline content grows.
    // Keep this field's corners bounded without changing state colors/widths.
    InputBorder? textBorder(InputBorder? border) => border is OutlineInputBorder
        ? border.copyWith(borderRadius: BorderRadius.circular(12))
        : border;
    return InputDecoration(
      labelText: '完整偏好文字',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      helperText: '最多 500 字；不會自動拆分或截短',
      border: textBorder(theme.border),
      enabledBorder: textBorder(theme.enabledBorder),
      focusedBorder: textBorder(theme.focusedBorder),
      errorBorder: textBorder(theme.errorBorder),
      focusedErrorBorder: textBorder(theme.focusedErrorBorder),
      disabledBorder: textBorder(theme.disabledBorder),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.withPolarity) ...[
              DropdownButtonFormField<String>(
                initialValue: _stance,
                decoration: const InputDecoration(labelText: '偏好方向'),
                items: const [
                  DropdownMenuItem(value: 'like', child: Text('喜歡')),
                  DropdownMenuItem(value: 'avoid', child: Text('不喜歡／避免')),
                ],
                onChanged: (v) => _stance = v ?? _stance,
                validator: (value) =>
                    value == null ? '請選擇喜好或不喜歡；不會替你推測方向。' : null,
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              key: const Key('preference-text'),
              controller: _text,
              minLines: 1,
              maxLines: 6,
              textAlignVertical: TextAlignVertical.center,
              decoration: _textDecoration(context),
              validator: (value) => PreferenceInput.validate(value ?? ''),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(
              context,
              widget.withPolarity ? (_text.text, _stance!) : _text.text,
            );
          }
        },
        child: const Text('儲存內容'),
      ),
    ],
  );
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}
