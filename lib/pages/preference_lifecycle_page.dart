import 'dart:async';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/memory_cache_events.dart';
import '../services/preference_lifecycle_errors.dart';
import '../services/preference_lifecycle_models.dart';

/// Full owner source, not the bounded profile cache. Receipts live only here.
class PreferenceLifecyclePage extends StatefulWidget {
  final String userId;
  final AyueV3ApiService? api;
  const PreferenceLifecyclePage({super.key, required this.userId, this.api});
  @override
  State<PreferenceLifecyclePage> createState() =>
      _PreferenceLifecyclePageState();
}

class _PreferenceLifecyclePageState extends State<PreferenceLifecyclePage> {
  late final AyueV3ApiService _api;
  late final MemoryCacheScope _scope;
  PreferenceSource? _source;
  PreferencePreview? _preview;
  String? _operationId, _error, _notice;
  bool _busy = false, _editing = false;
  List<String> _prefers = [], _avoids = [];
  final _consents = List<bool>.filled(5, false);
  final _scroll = ScrollController();
  bool get _current => mounted && _scope.current && _scope.cacheable;
  bool get _writable =>
      _current &&
      !AppSession.instance.readOnly &&
      !_busy &&
      _operationId == null;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? AyueV3ApiService();
    _scope = MemoryCacheScope.capture(widget.userId);
    AppSession.instance.addListener(_sessionChanged);
    unawaited(_load());
  }

  void _sessionChanged() {
    if (!mounted || _scope.current && !AppSession.instance.readOnly) return;
    setState(() {
      _source = null;
      _preview = null;
      _operationId = null;
      _prefers = [];
      _avoids = [];
      _consents.fillRange(0, 5, false);
      _error = '登入狀態已變更或離線，請重新登入／連線後開啟偏好頁。';
    });
  }

  void _resetReview() {
    _preview = null;
    _consents.fillRange(0, 5, false);
  }

  void _showFeedback() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _load() async {
    if (!_current || _operationId != null) return;
    setState(() {
      _busy = true;
      _error = null;
      _resetReview();
      _editing = false;
    });
    try {
      final source = await _api.getPreferenceSource(widget.userId);
      if (!_current) return;
      setState(() {
        _source = source;
        _prefers = List.of(source.prefers);
        _avoids = List.of(source.avoids);
      });
    } catch (e) {
      if (_current) {
        setState(() {
          _source = null;
          _prefers = [];
          _avoids = [];
          _error = preferenceErrorMessage(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _showFeedback();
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
        setState(() => _error = '偏好已變更或預覽到期，已重新讀取。請再次檢視與確認，未重送原提交。');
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
      setState(() => _error = preferenceErrorMessage(error));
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
      index == null ? '新增完整偏好' : '修改完整偏好',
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
      if (mounted) setState(() => _busy = false);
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
      if (mounted) setState(() => _busy = false);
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
            ? '完整偏好已儲存。向量若尚未備妥，仍可使用精確配對；不代表儲存失敗。'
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
      if (mounted) setState(() => _busy = false);
    }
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
    setState(() {
      _busy = true;
      _error = null;
      _resetReview();
    });
    try {
      await _api.addProfileMemory(
        userId: widget.userId,
        label: value.$1,
        stance: value.$2,
        requestId: 'preference-ui-${DateTime.now().microsecondsSinceEpoch}',
      );
      await _load();
      if (_current) setState(() => _notice = '偏好已儲存。語意配對資料由後端準備，不影響精確配對。');
    } catch (e) {
      await _failure(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(PreferenceSourceItem item) async {
    if (!_writable || !item.verified || !item.actionable) return;
    final value = await _textDialog('修改偏好', item.text);
    if (value == null || value == item.text || !_current || !_writable) return;
    setState(() {
      _busy = true;
      _error = null;
      _resetReview();
    });
    try {
      await _api.correctProfileMemory(
        userId: widget.userId,
        key: item.key!,
        value: value,
      );
      await _load();
      if (_current) setState(() => _notice = '修改已儲存，新的偏好身分與語意資料由後端處理。');
    } catch (e) {
      await _failure(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(PreferenceSourceItem item) async {
    if (!_writable || !item.actionable) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('停止使用這項偏好？'),
        content: const Text('只退休你的偏好關聯；不刪除其他人的偏好或原始聊天。'),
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
    if (confirmed != true || !_current || !_writable) return;
    setState(() {
      _busy = true;
      _error = null;
      _resetReview();
    });
    try {
      await _api.disableProfileMemory(userId: widget.userId, key: item.key!);
      await _load();
      if (_current) setState(() => _notice = '已停止使用你的偏好關聯，不影響其他人。');
    } catch (e) {
      await _failure(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String title, List<String> values) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (values.isEmpty) const Text('伺服器明確回傳：目前沒有記錄。'),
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
          Text('伺服器變更預覽', style: Theme.of(context).textTheme.titleLarge),
          const Text('以下是伺服器確認的完整文字。請逐筆檢視；此刻尚未儲存。'),
          _section('確認後的喜好', preview.prefers),
          _section('確認後的不喜歡', preview.avoids),
          Text('將退休你的 ${preview.retiredAssociations} 個 legacy 關聯，不影響其他 owner。'),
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
                  '我同意退休自己的舊偏好關聯',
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
  @override
  Widget build(BuildContext context) {
    final source = _source;
    return Scaffold(
      appBar: AppBar(
        title: const Text('完整偏好與確認'),
        actions: [
          IconButton(
            tooltip: '重新讀取完整偏好',
            onPressed: _busy || _operationId != null ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _error!,
                    key: const Key('preference-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_notice!, key: const Key('preference-notice')),
                ),
              if (_operationId != null) ...[
                const Text('提交結果待確認；不會重送 complete-set。'),
                OutlinedButton(
                  onPressed: _busy ? null : () => _resolve(),
                  child: const Text('查詢處理狀態'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _resolve(reconcile: true),
                  child: const Text('完成資料同步'),
                ),
              ],
              if (source != null) ...[
                if (source.empty)
                  const Text('目前沒有偏好，不需要 migration 確認。可以直接新增第一筆。'),
                if (source.confirmationRequired) ...[
                  Text(
                    '需要本人確認完整偏好',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text('這些是目前記錄，不代表你已確認。你仍可搜尋；不會靜默遷移。'),
                  if (!source.bootstrapEnabled)
                    const Text('後端尚未啟用完整集合確認，目前只供檢視。'),
                  if (_editing) ...[
                    _draftSection('喜好', 'PREFERS', _prefers),
                    _draftSection('不喜歡', 'AVOIDS', _avoids),
                  ] else ...[
                    _section('目前記錄的喜好', source.prefers),
                    _section('目前記錄的不喜歡', source.avoids),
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
                    onPressed: _writable && source.bootstrapEnabled
                        ? _prepare
                        : null,
                    child: const Text('確認這是完整偏好 — 檢視變更'),
                  ),
                ] else ...[
                  _section('目前記錄的喜好', source.prefers),
                  _section('目前記錄的不喜歡', source.avoids),
                ],
                if (_preview != null) _review(_preview!),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _writable ? _add : null,
                  icon: const Icon(Icons.add),
                  label: const Text('新增一筆偏好'),
                ),
                if (source.items.isNotEmpty)
                  Text('逐筆管理', style: Theme.of(context).textTheme.titleMedium),
                for (final item in source.items)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            item.polarity == 'PREFERS' ? '喜好' : '不喜歡',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          SelectableText(item.text),
                          if (!item.actionable)
                            const Text('伺服器尚未提供操作識別，目前僅供檢視；App 不會自行產生 key。')
                          else
                            Wrap(
                              children: [
                                if (item.verified)
                                  TextButton(
                                    onPressed: _writable
                                        ? () => _edit(item)
                                        : null,
                                    child: const Text('修改偏好'),
                                  ),
                                TextButton(
                                  onPressed: _writable
                                      ? () => _delete(item)
                                      : null,
                                  child: const Text('刪除我的偏好'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
              ] else if (!_busy)
                OutlinedButton(
                  onPressed: _scope.current && _operationId == null
                      ? _load
                      : null,
                  child: const Text('重新讀取'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_sessionChanged);
    _scroll.dispose();
    if (widget.api == null) _api.dispose();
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
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.withPolarity)
              DropdownButtonFormField<String>(
                initialValue: _stance,
                decoration: const InputDecoration(labelText: '明確選擇偏好方向'),
                items: const [
                  DropdownMenuItem(value: 'like', child: Text('喜好')),
                  DropdownMenuItem(value: 'avoid', child: Text('不喜歡／避免')),
                ],
                onChanged: (v) => _stance = v ?? _stance,
                validator: (value) =>
                    value == null ? '請選擇喜好或不喜歡；不會替你推測方向。' : null,
              ),
            TextFormField(
              key: const Key('preference-text'),
              controller: _text,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '完整偏好文字',
                helperText: '最多 500 個 Unicode 字元；不會拆分或截短',
              ),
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
