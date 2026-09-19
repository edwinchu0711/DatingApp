import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import '../widgets/custom_widgets.dart';

class AyueMemoryPage extends StatefulWidget {
  final String userId;
  final String? otherUserId;
  final String? otherUserName;

  const AyueMemoryPage({
    super.key,
    required this.userId,
    this.otherUserId,
    this.otherUserName,
  });

  @override
  State<AyueMemoryPage> createState() => _AyueMemoryPageState();
}

class _AyueMemoryPageState extends State<AyueMemoryPage> {
  final AyueV3ApiService _api = AyueV3ApiService();
  final Set<String> _busyKeys = <String>{};
  List<AyueProfileMemory> _memories = const [];
  List<AyueRelationshipMemory> _relationshipMemories = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        widget.otherUserId == null
            ? _api.getProfileMemories(widget.userId)
            : Future<List<AyueProfileMemory>>.value(const []),
        _api.getRelationshipMemories(
          widget.userId,
          otherUserId: widget.otherUserId,
        ),
      ]);
      final memories = results[0] as List<AyueProfileMemory>;
      final relationshipMemories = results[1] as List<AyueRelationshipMemory>;
      if (!mounted) return;
      setState(() {
        _memories = memories;
        _relationshipMemories = relationshipMemories;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('無法讀取阿月記憶：$error')));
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
    if (_busyKeys.contains(memory.memoryId)) return;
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
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('暫時無法更新這則關係記憶：$error')));
      }
    } finally {
      if (mounted) setState(() => _busyKeys.remove(memory.memoryId));
    }
  }

  Future<void> _disable(AyueProfileMemory memory) async {
    if (_busyKeys.contains(memory.key)) return;
    setState(() => _busyKeys.add(memory.key));
    try {
      await _api.disableProfileMemory(userId: widget.userId, key: memory.key);
      await _load();
    } catch (error) {
      if (mounted) {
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
      ),
      body: DreamyBackground(
        child: _loading
            ? const Center(child: TypingIndicator(label: '正在整理記憶'))
            : _buildMemoryList(topInset),
      ),
    );
  }

  Widget _buildMemoryList(double topInset) {
    if (_memories.isEmpty && _relationshipMemories.isEmpty) {
      return ListView(
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, topInset, 16, 32),
        children: const [
          DreamyEmptyState(
            icon: Icons.psychology_alt_outlined,
            title: '目前沒有長期記憶',
            message: '阿月只會顯示已通過後端驗證的本人記憶。',
          ),
        ],
      );
    }
    final children = <Widget>[];
    if (_relationshipMemories.isNotEmpty) {
      children.add(
        Text('你對關係的看法', style: Theme.of(context).textTheme.titleMedium),
      );
      children.add(const SizedBox(height: 6));
      children.add(
        Text(
          '只有你的阿月看得到；刪除記憶不會刪除原聊天。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
      children.add(const SizedBox(height: 12));
      for (final memory in _relationshipMemories) {
        children.add(_relationshipMemoryCard(memory));
        children.add(const SizedBox(height: 10));
      }
    }
    if (_memories.isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 12));
      children.add(
        Text('你的偏好', style: Theme.of(context).textTheme.titleMedium),
      );
      children.add(const SizedBox(height: 12));
      for (final memory in _memories) {
        children.add(_profileMemoryCard(memory));
        children.add(const SizedBox(height: 10));
      }
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(16, topInset, 16, 32),
      physics: const ClampingScrollPhysics(),
      children: children,
    );
  }

  Widget _relationshipMemoryCard(AyueRelationshipMemory memory) {
    final busy = _busyKeys.contains(memory.memoryId);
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(facet.text),
                    ),
                  ),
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
                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  ),
                ],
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
    return GlassCard(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(_memoryIcon(memory.stance), color: DreamyColors.brand(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              memory.label,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          TextButton(
            onPressed: busy ? null : () => _disable(memory),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('不是這樣'),
          ),
        ],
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
    _api.dispose();
    super.dispose();
  }
}
