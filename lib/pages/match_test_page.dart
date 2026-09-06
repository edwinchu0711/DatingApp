import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/match_test_service.dart';
import '../widgets/custom_widgets.dart';

class MatchTestPage extends StatefulWidget {
  final String userId;
  final MatchTestService? service;

  const MatchTestPage({super.key, required this.userId, this.service});

  @override
  State<MatchTestPage> createState() => _MatchTestPageState();
}

class _MatchTestPageState extends State<MatchTestPage> {
  late final MatchTestService _service = widget.service ?? MatchTestService();
  MatchTestOverview? _overview;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final overview = await _service.getOverview(widget.userId);
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '目前無法讀取配對測試資料。';
      });
    }
  }

  Future<void> _copyLogin(MatchTestAccount account) async {
    final password = _overview?.sharedPassword ?? '';
    await Clipboard.setData(ClipboardData(text: '${account.email}\n$password'));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已複製 ${account.email} 與共同密碼')));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('配對測試'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '配對狀態'),
              Tab(text: '測試帳號'),
            ],
          ),
        ),
        body: DreamyBackground(child: _buildBody(context)),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: TypingIndicator(label: '正在讀取配對測試資料'));
    }
    if (_error != null || _overview == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error ?? '目前無法讀取配對測試資料。'),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('重試')),
          ],
        ),
      );
    }
    return TabBarView(
      children: [_proposalList(context), _accountList(context)],
    );
  }

  Widget _header(BuildContext context, String text) {
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(Icons.science_outlined, color: DreamyColors.brand(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$text\n共同密碼：${_overview!.sharedPassword}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _proposalList(BuildContext context) {
    final proposals = _overview!.proposals;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('match-test-proposals'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _header(context, '查看誰配到誰，以及下一步該登入哪個帳號。'),
          const SizedBox(height: 16),
          if (proposals.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(child: Text('目前還沒有測試配對')),
            ),
          for (final proposal in proposals) ...[
            GlassCard(
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${proposal.from.displayName} → ${proposal.to.displayName}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      VibeTag(proposal.statusLabel),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('${proposal.from.email} → ${proposal.to.email}'),
                  if (proposal.waitingFor != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '接下來請登入：${proposal.waitingFor!.email}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _copyLogin(proposal.waitingFor!),
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('複製登入資料'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _accountList(BuildContext context) {
    final groups = <String, List<MatchTestAccount>>{};
    for (final account in _overview!.accounts) {
      groups.putIfAbsent(account.topic, () => []).add(account);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('match-test-accounts'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _header(context, '共 ${_overview!.accounts.length} 個可登入測試帳號。'),
          const SizedBox(height: 16),
          for (final entry in groups.entries) ...[
            GlassCard(
              radius: 20,
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                initiallyExpanded: entry.key == '既有測試帳號',
                title: Text('${entry.key}（${entry.value.length}）'),
                children: [
                  for (final account in entry.value)
                    ListTile(
                      title: Text(account.displayName),
                      subtitle: Text(
                        '${account.email}\n${account.currentContext}',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: '複製登入資料',
                        onPressed: () => _copyLogin(account),
                        icon: const Icon(Icons.copy_rounded),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (widget.service == null) _service.dispose();
    super.dispose();
  }
}
