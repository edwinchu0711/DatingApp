import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import '../services/app_session.dart';
import '../services/memory_cache_events.dart';
import '../services/memory_cache_repository.dart';
import '../widgets/custom_widgets.dart';
import 'preference_lifecycle_page.dart';

class AyueMemoryPage extends StatefulWidget {
  final String userId;
  final String? otherUserId;
  final String? otherUserName;
  final AyueV3ApiService? api;
  final MemoryCacheRepository? repository;

  const AyueMemoryPage({
    super.key,
    required this.userId,
    this.otherUserId,
    this.otherUserName,
    this.api,
    this.repository,
  });

  @override
  State<AyueMemoryPage> createState() => _AyueMemoryPageState();
}

class _AyueMemoryPageState extends State<AyueMemoryPage> {
  late final AyueV3ApiService _api;
  late final MemoryCacheRepository _repository;
  late final MemoryCacheScope _scope;
  StreamSubscription<MemoryCacheChange>? _cacheSubscription;
  final Set<String> _busyKeys = <String>{};
  List<AyueProfileMemory> _memories = const [];
  List<AyueRelationshipMemory> _relationshipMemories = const [];
  bool _loading = true;
  bool _refreshing = false;
  bool _reloadRequested = false;
  String? _loadError;
  String? _profileError;
  String? _relationshipError;
  bool _hasProfileSnapshot = false;
  bool _hasRelationshipSnapshot = false;
  int _mutationRevision = 0;

  bool get _current => mounted && _scope.current;
  bool get _canEdit => _current && !AppSession.instance.readOnly;

  @override
  void initState() {
    super.initState();
    _scope = MemoryCacheScope.capture(widget.userId);
    _repository = widget.repository ?? MemoryCacheRepository.instance;
    _api = widget.api ?? _repository.api;
    final snapshot = _repository.peek(
      widget.userId,
      otherUserId: widget.otherUserId,
    );
    _hasProfileSnapshot =
        widget.otherUserId != null || snapshot.profile != null;
    _hasRelationshipSnapshot = snapshot.relationships != null;
    _memories = snapshot.profile ?? const [];
    _relationshipMemories = snapshot.relationships ?? const [];
    _loading = snapshot.profile == null && snapshot.relationships == null;
    _cacheSubscription = _repository.updates.listen(_onCacheChange);
    AppSession.instance.addListener(_onSessionChanged);
    _load();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {
      if (_scope.current) return;
      _memories = const [];
      _relationshipMemories = const [];
      _loading = false;
      _loadError = '登入狀態已變更，請重新開啟記憶頁。';
    });
  }

  void _onCacheChange(MemoryCacheChange change) {
    if (!_current || change.scope.key != _scope.key) return;
    if (change.kind == MemoryCacheKind.profile && widget.otherUserId != null) {
      return;
    }
    _mutationRevision++;
    setState(() {
      if (change.kind == MemoryCacheKind.profile &&
          widget.otherUserId == null) {
        _memories = MemoryCacheRepository.applyProfileChange(_memories, change);
      } else if (change.kind == MemoryCacheKind.relationship) {
        _relationshipMemories = MemoryCacheRepository.applyRelationshipChange(
          _relationshipMemories,
          change,
          otherUserId: widget.otherUserId,
        );
      }
    });
    unawaited(_load());
  }

  void _updateLoadError() {
    final errors = [_profileError, _relationshipError].whereType<String>();
    _loadError = errors.isEmpty ? null : errors.join('\n');
  }

  Future<void> _load() async {
    if (!_current) return;
    if (AppSession.instance.readOnly) {
      setState(() {
        _loading = false;
        _loadError = '目前離線，先顯示此裝置上的記憶；重新連線後才能更新或修改。';
      });
      return;
    }
    if (_refreshing) {
      _reloadRequested = true;
      return;
    }
    setState(() => _refreshing = true);
    Future<void> loadProfile() async {
      if (widget.otherUserId != null) return;
      try {
        final memories = await _repository.loadProfile(
          widget.userId,
          forceRefresh: true,
          fetch: () => _api.getProfileMemories(widget.userId),
        );
        if (!_current) return;
        setState(() {
          _memories = memories;
          _hasProfileSnapshot = true;
          _profileError = null;
          _loading = false;
          _updateLoadError();
        });
      } on MemoryCacheInvalidated {
        if (_current) _reloadRequested = true;
      } catch (_) {
        if (!_current) return;
        setState(() {
          _profileError = _hasProfileSnapshot
              ? '偏好更新失敗，先顯示上次資料。'
              : '目前無法讀取你的偏好，請稍後重試。';
          _updateLoadError();
        });
      }
    }

    Future<void> loadRelationships() async {
      try {
        final memories = await _repository.loadRelationships(
          widget.userId,
          otherUserId: widget.otherUserId,
          forceRefresh: true,
          fetch: () => _api.getRelationshipMemories(
            widget.userId,
            otherUserId: widget.otherUserId,
          ),
        );
        if (!_current) return;
        setState(() {
          _relationshipMemories = memories;
          _hasRelationshipSnapshot = true;
          _relationshipError = null;
          _loading = false;
          _updateLoadError();
        });
      } on MemoryCacheInvalidated {
        if (_current) _reloadRequested = true;
      } catch (_) {
        if (!_current) return;
        setState(() {
          _relationshipError = _hasRelationshipSnapshot
              ? '關係記憶更新失敗，先顯示上次資料。'
              : '目前無法讀取關係記憶，請稍後重試。';
          _updateLoadError();
        });
      }
    }

    try {
      await Future.wait([loadProfile(), loadRelationships()]);
    } finally {
      final reloadAgain = _reloadRequested;
      _reloadRequested = false;
      if (mounted) {
        setState(() {
          _refreshing = false;
          _loading = false;
        });
      }
      if (reloadAgain && _current) unawaited(_load());
    }
  }

  Future<void> _editRelationship(AyueRelationshipMemory memory) async {
    final controller = TextEditingController(text: memory.statement);
    final statement = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('關於 ${memory.otherDisplayName}'),
        content: TextField(
          controller: controller,
          maxLength: 300,
          maxLines: 4,
          decoration: const InputDecoration(labelText: '你現在的看法'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('儲存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (statement == null ||
        statement.isEmpty ||
        statement == memory.statement) {
      return;
    }
    await _changeRelationship(memory, statement: statement);
  }

  Future<void> _deleteRelationship(AyueRelationshipMemory memory) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除這則關係記憶？'),
        content: const Text('只會刪除阿月整理的記憶，原本的聊天訊息仍會保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _changeRelationship(memory, delete: true);
  }

  Future<void> _editRelationshipFacet(
    AyueRelationshipMemory memory,
    AyueRelationshipFacet facet,
  ) async {
    final controller = TextEditingController(text: facet.text);
    final statement = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改這項看法'),
        content: AnimatedInputField(
          controller: controller,
          label: '你現在的看法',
          hint: '寫下你此刻對這段關係的感受',
          prefixIcon: Icons.edit_note_outlined,
          maxLines: 3,
          maxLength: 300,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('儲存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (statement == null || statement.isEmpty || statement == facet.text) {
      return;
    }
    await _changeRelationship(
      memory,
      statement: statement,
      facetId: facet.facetId,
    );
  }

  Future<void> _deleteRelationshipFacet(
    AyueRelationshipMemory memory,
    AyueRelationshipFacet facet,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除這項看法？'),
        content: Text(facet.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _changeRelationship(memory, facetId: facet.facetId, delete: true);
    }
  }

  Future<void> _changeRelationship(
    AyueRelationshipMemory memory, {
    String? statement,
    String? facetId,
    bool delete = false,
  }) async {
    if (!_canEdit || _busyKeys.contains(memory.memoryId)) return;
    final revision = _mutationRevision;
    setState(() => _busyKeys.add(memory.memoryId));
    try {
      await _api.updateRelationshipMemory(
        userId: widget.userId,
        memoryId: memory.memoryId,
        expectedVersion: memory.version,
        statement: statement,
        facetId: facetId,
        delete: delete,
      );
      if (_current && revision == _mutationRevision) await _load();
    } catch (error) {
      if (mounted && _scope.current) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('暫時無法更新這則關係記憶：$error')));
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(memory.memoryId));
    }
  }

  Future<void> _disable(AyueProfileMemory memory) async {
    if (!_canEdit || _busyKeys.contains(memory.key)) return;
    final revision = _mutationRevision;
    setState(() => _busyKeys.add(memory.key));
    try {
      await _api.disableProfileMemory(userId: widget.userId, key: memory.key);
      if (_current && revision == _mutationRevision) await _load();
    } catch (error) {
      if (mounted && _scope.current) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('暫時無法撤銷這則記憶：$error')));
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(memory.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top + kToolbarHeight + 12;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          widget.otherUserName?.trim().isNotEmpty == true
              ? '關於 ${widget.otherUserName}'
              : '阿月記住的事',
        ),
        actions: [
          if (widget.otherUserId == null)
            IconButton(
              tooltip: '管理完整偏好',
              onPressed: _canEdit
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PreferenceLifecyclePage(
                          userId: widget.userId,
                          api: _api,
                        ),
                      ),
                    )
                  : null,
              icon: const Icon(Icons.tune),
            ),
          IconButton(
            tooltip: '重新整理記憶',
            onPressed: _refreshing ? null : _load,
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: DreamyBackground(
        child: _loading
            ? const Center(child: TypingIndicator(label: '正在整理記憶'))
            : _buildMemoryList(topInset),
      ),
    );
  }

  Widget _buildMemoryList(double topInset) {
    final children = <Widget>[_memoryIntro(), const SizedBox(height: 18)];
    if (_loadError != null) {
      children.add(_memoryLoadErrorCard());
      children.add(const SizedBox(height: 16));
    }
    if (_memories.isEmpty && _relationshipMemories.isEmpty) {
      if (_refreshing && (!_hasProfileSnapshot || !_hasRelationshipSnapshot)) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        );
      } else if (_loadError == null) {
        children.add(
          const DreamyEmptyState(
            icon: Icons.psychology_alt_outlined,
            title: '目前沒有長期記憶',
            message: '和阿月分享你的偏好後，已確認的記憶會出現在這裡。',
          ),
        );
      }
      return _memoryListView(children, topInset);
    }
    if (_relationshipMemories.isNotEmpty) {
      children.add(
        _sectionHeading(
          icon: Icons.favorite_outline_rounded,
          title: '你對關係的看法',
          subtitle: '只有你的阿月看得到；刪除記憶不會刪除原聊天。',
        ),
      );
      children.add(const SizedBox(height: 10));
      for (final memory in _relationshipMemories) {
        children.add(_relationshipMemoryCard(memory));
        children.add(const SizedBox(height: 10));
      }
    }
    if (_memories.isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 12));
      children.add(
        _sectionHeading(
          icon: Icons.tune_rounded,
          title: '你的偏好',
          subtitle: '你可以隨時撤銷不符合現在想法的記憶。',
        ),
      );
      children.add(const SizedBox(height: 10));
      for (final memory in _memories) {
        children.add(_profileMemoryCard(memory));
        children.add(const SizedBox(height: 10));
      }
    }
    return _memoryListView(children, topInset);
  }

  Widget _memoryListView(List<Widget> children, double topInset) {
    return ListView(
      padding: EdgeInsets.fromLTRB(16, topInset, 16, 32),
      physics: const ClampingScrollPhysics(),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _memoryLoadErrorCard() {
    final hasExistingData =
        _memories.isNotEmpty || _relationshipMemories.isNotEmpty;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.sync_problem_rounded,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _loadError!,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 3),
                Text(
                  hasExistingData ? '你仍可查看、修改或刪除目前畫面上的記憶。' : '請確認網路後再試一次。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _refreshing ? null : _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重試'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memoryIntro() {
    final name = widget.otherUserName?.trim();
    final title = name?.isNotEmpty == true ? '關於 $name' : '阿月記住的事';
    final description = name?.isNotEmpty == true
        ? '這裡整理你和 $name 的關係記憶，內容只提供給你的阿月。'
        : '這裡整理阿月已確認的偏好與關係記憶，讓每次互動都更貼近你。';
    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            color: DreamyColors.brand(context),
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(description, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeading({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: DreamyColors.brand(context), size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 3),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  Widget _relationshipMemoryCard(AyueRelationshipMemory memory) {
    final busy = !_canEdit || _busyKeys.contains(memory.memoryId);
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            memory.otherDisplayName,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (memory.topic.isNotEmpty)
            Text(memory.topic, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Text(memory.statement),
          if (memory.facets.length > 1) ...[
            const SizedBox(height: 12),
            Text('個別管理', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            for (final facet in memory.facets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(facet.text),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        children: [
                          IconButton(
                            tooltip: '修改這項看法',
                            onPressed: busy
                                ? null
                                : () => _editRelationshipFacet(memory, facet),
                            icon: const Icon(Icons.edit_outlined, size: 19),
                          ),
                          IconButton(
                            tooltip: '刪除這項看法',
                            onPressed: busy
                                ? null
                                : () => _deleteRelationshipFacet(memory, facet),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Wrap(
                    children: [
                      TextButton(
                        onPressed: () => _editRelationship(memory),
                        child: Text(memory.facets.length > 1 ? '整組修改' : '修改'),
                      ),
                      TextButton(
                        onPressed: () => _deleteRelationship(memory),
                        child: Text(memory.facets.length > 1 ? '整組刪除' : '刪除'),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _profileMemoryCard(AyueProfileMemory memory) {
    final busy = _busyKeys.contains(memory.key);
    final unavailable = !_canEdit || memory.key.isEmpty;
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final action = TextButton(
            onPressed: busy || unavailable ? null : () => _disable(memory),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('不是這樣'),
          );
          final heading = Row(
            children: [
              Icon(
                _memoryIcon(memory.stance),
                color: DreamyColors.brand(context),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  memory.label,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          );
          if (constraints.maxWidth < 360) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                Align(alignment: Alignment.centerRight, child: action),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: heading),
              action,
            ],
          );
        },
      ),
    );
  }

  IconData _memoryIcon(String stance) {
    return switch (stance) {
      'dislike' || 'avoid' => Icons.block_outlined,
      'require' => Icons.check_circle_outline,
      _ => Icons.favorite_border,
    };
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_onSessionChanged);
    unawaited(_cacheSubscription?.cancel());
    super.dispose();
  }
}
