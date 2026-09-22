import 'dart:async';

import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/agent_quota_service.dart';
import '../widgets/chat_composer_input.dart';
import '../widgets/custom_widgets/dreamy_colors.dart';
import '../widgets/custom_widgets/glass_widgets.dart';

class AgentQuotaPage extends StatefulWidget {
  const AgentQuotaPage({super.key, this.service});
  final AgentQuotaService? service;
  @override
  State<AgentQuotaPage> createState() => _AgentQuotaPageState();
}

class _AgentQuotaPageState extends State<AgentQuotaPage> {
  AgentQuotaService get _service =>
      widget.service ?? AgentQuotaService.instance;
  final _code = TextEditingController();
  Map<String, dynamic>? _quota;
  String? _error;
  bool _redeeming = false;
  bool _refreshing = false;
  int _generation = 0;
  late String? _sessionUserId;
  late int _sessionEpoch;

  @override
  void initState() {
    super.initState();
    _sessionUserId = AppSession.instance.userId;
    _sessionEpoch = AppSession.instance.epoch;
    AppSession.instance.addListener(_sessionChanged);
    _service.revision.addListener(_refresh);
    final cached = _service.cachedSnapshot;
    if (cached != null) _quota = cached;
    if (!_service.hasFreshSnapshot) {
      unawaited(_refresh(forceFresh: true));
    }
  }

  void _sessionChanged() {
    final session = AppSession.instance;
    if (session.userId == _sessionUserId &&
        session.epoch == _sessionEpoch &&
        session.mode == SessionMode.online) {
      return;
    }
    _sessionUserId = session.userId;
    _sessionEpoch = session.epoch;
    _generation++;
    if (mounted) {
      setState(() {
        _quota = null;
        _error = null;
        _refreshing = false;
      });
    }
    if (session.mode == SessionMode.online && session.userId != null) {
      unawaited(_refresh(forceFresh: true));
    }
  }

  Future<void> _refresh({bool forceFresh = true}) async {
    final generation = ++_generation;
    if (mounted) setState(() => _refreshing = true);
    try {
      final quota = await _service.load(forceFresh: forceFresh);
      if (!mounted || generation != _generation) return;
      setState(() {
        _quota = quota;
        _error = null;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _error = _quota == null
              ? agentQuotaUnavailable
              : '更新失敗，目前顯示上次資料。',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _redeem() async {
    if (_redeeming || _code.text.isEmpty) return;
    final generation = ++_generation;
    setState(() {
      _redeeming = true;
      _refreshing = false;
    });
    try {
      final result = await _service.redeem(_code.text);
      if (!mounted || generation != _generation) return;
      final status = result['status'];
      setState(
        () => _quota = Map<String, dynamic>.from(result['quota'] as Map),
      );
      final message = switch (status) {
        'redeemed' => '已開啟無限額度',
        'already_redeemed' => '此帳號已使用過這個代碼',
        _ => '代碼無效或已停用',
      };
      if (status == 'redeemed') _code.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) await _service.warn(agentQuotaUnavailable);
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }

  @override
  void dispose() {
    AppSession.instance.removeListener(_sessionChanged);
    _service.revision.removeListener(_refresh);
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quota = _quota;
    return Scaffold(
      backgroundColor: DreamyColors.background(context),
      appBar: AppBar(
        title: const Text('Agent額度'),
        backgroundColor: DreamyColors.background(context),
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '重新整理額度',
            onPressed: _refreshing ? null : _refresh,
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
      body: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _introCard(),
                  const SizedBox(height: 16),
                  if (_error != null) ...[
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _error!,
                            style: TextStyle(
                              color: DreamyColors.textSubColor(context),
                            ),
                          ),
                          if (quota != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '以下數字是上次成功讀取的額度。',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          TextButton(
                            onPressed: _refresh,
                            child: const Text('重試'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (quota == null && _error == null)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (quota != null) ...[
                    _balanceCard(quota),
                    const SizedBox(height: 16),
                    _usageCard(quota),
                    const SizedBox(height: 16),
                    _redemptionCard(),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _introCard() => _card(
    Row(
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
              Text('阿月使用額度', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '查看每日額度、使用明細，或輸入代碼開啟專屬額度。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: DreamyColors.surface(context),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: DreamyColors.border(context).withValues(alpha: 0.45),
      ),
    ),
    child: child,
  );

  Widget _balanceCard(Map<String, dynamic> quota) {
    final unlimited = quota['infinity'] == true;
    final percent = (quota['remaining_percent'] as num).clamp(0, 100);
    final refillTime = quota['refill_time']?.toString() ?? '00:00';
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '剩餘額度',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: DreamyColors.textSubColor(context),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            unlimited ? '無限' : '${percent.round()}%',
            style: TextStyle(
              fontSize: 44,
              height: 1.1,
              fontWeight: FontWeight.w600,
              letterSpacing: -1,
              color: DreamyColors.textPrimaryColor(context),
            ),
          ),
          const SizedBox(height: 20),
          if (!unlimited) ...[
            LinearProgressIndicator(
              value: percent.toDouble() / 100,
              minHeight: 12,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: DreamyColors.surface2(context),
              color: DreamyColors.brand(context),
              semanticsLabel: '剩餘額度',
              semanticsValue: '${percent.round()}%',
            ),
            const SizedBox(height: 20),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 18,
                color: DreamyColors.textSubColor(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unlimited ? '已啟用無限額度' : '每日 $refillTime 補充額度',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                        color: DreamyColors.textPrimaryColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _usageCard(Map<String, dynamic> quota) => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '累計已使用',
          style: TextStyle(
            fontSize: 14,
            color: DreamyColors.textSubColor(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${formatAgentTokens(quota['used_tokens'] as num)} token',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w600,
            color: DreamyColors.textPrimaryColor(context),
          ),
        ),
        const SizedBox(height: 16),
        Divider(
          height: 1,
          color: DreamyColors.border(context).withValues(alpha: 0.6),
        ),
        const SizedBox(height: 6),
        _row(
          '配對阿月',
          quota['matching_tokens'] as num,
          Icons.people_outline_rounded,
        ),
        _row('阿月悄悄話', quota['private_tokens'] as num, Icons.forum_outlined),
        _row('語音阿月', quota['voice_tokens'] as num, Icons.mic_none_rounded),
      ],
    ),
  );

  Widget _redemptionCard() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '額度代碼',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: DreamyColors.textPrimaryColor(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '輸入代碼，套用專屬額度。',
          style: TextStyle(
            fontSize: 13,
            color: DreamyColors.textSubColor(context),
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final input = SystemInputField(
              controller: _code,
              enabled: !_redeeming,
              hint: '輸入代碼',
              maxLength: 128,
              counterText: '',
              fontSize: 14,
              textInputAction: TextInputAction.done,
              keyboardType: TextInputType.visiblePassword,
              contentPadding: ChatComposerInput.adaptivePadding(
                context,
                isDrift: true,
              ),
              borderWidth: 2,
              borderColor: DreamyColors.border(context),
              onSubmitted: (_) => _redeem(),
            );
            final redeemButton = GlowButton(
              onPressed: _redeeming ? null : _redeem,
              height: 46,
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _redeeming
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: DreamyColors.brandForeground(context),
                      ),
                    )
                  : Text(
                      '兌換',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 14,
                        color: DreamyColors.brandForeground(context),
                      ),
                    ),
            );
            if (constraints.maxWidth < 360) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  input,
                  const SizedBox(height: 10),
                  SizedBox(width: double.infinity, child: redeemButton),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: input),
                const SizedBox(width: 8),
                redeemButton,
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _row(String label, num tokens, IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 11),
    child: Row(
      children: [
        Icon(icon, size: 19, color: DreamyColors.textSubColor(context)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: DreamyColors.textPrimaryColor(context),
            ),
          ),
        ),
        Flexible(
          child: Text(
            '${formatAgentTokens(tokens)} token',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: DreamyColors.textPrimaryColor(context),
            ),
          ),
        ),
      ],
    ),
  );
}
