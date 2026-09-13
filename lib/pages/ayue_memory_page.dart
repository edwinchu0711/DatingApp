import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import '../widgets/custom_widgets.dart';

class AyueMemoryPage extends StatefulWidget {
  final String userId;

  const AyueMemoryPage({super.key, required this.userId});

  @override
  State<AyueMemoryPage> createState() => _AyueMemoryPageState();
}

class _AyueMemoryPageState extends State<AyueMemoryPage> {
  final AyueV3ApiService _api = AyueV3ApiService();
  final Set<String> _busyKeys = <String>{};
  List<AyueProfileMemory> _memories = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final memories = await _api.getProfileMemories(widget.userId);
      if (!mounted) return;
      setState(() {
        _memories = memories;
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
      appBar: AppBar(title: const Text('阿月記住的事')),
      body: DreamyBackground(
        child: _loading
            ? const Center(child: TypingIndicator(label: '正在整理記憶'))
            : _memories.isEmpty
                ? ListView(
                    physics: const ClampingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(16, topInset, 16, 32),
                    children: const [
                      DreamyEmptyState(
                        icon: Icons.psychology_alt_outlined,
                        title: '目前沒有長期偏好',
                        message: '阿月只會顯示已通過後端驗證的 owner 記憶。',
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(16, topInset, 16, 32),
                    physics: const ClampingScrollPhysics(),
                    itemCount: _memories.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final memory = _memories[index];
                          final busy = _busyKeys.contains(memory.key);
                          return GlassCard(
                            radius: 18,
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Icon(
                                  _memoryIcon(memory.stance),
                                  color: DreamyColors.brand(context),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        memory.label,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleSmall,
                                      ),
                                      if (const {
                                        'like', 'require', 'dislike', 'avoid',
                                      }.contains(memory.stance))
                                        Text(
                                          memory.stance == 'dislike' ||
                                                  memory.stance == 'avoid'
                                              ? 'avoid'
                                              : 'prefer',
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => _disable(memory),
                                  child: busy
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text('不是這樣'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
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
