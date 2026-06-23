import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';

class MatchResultsPage extends StatefulWidget {
  static final GlobalKey<State<MatchResultsPage>> sharedKey =
      GlobalKey<State<MatchResultsPage>>();

  final bool autoStart;

  const MatchResultsPage({super.key, this.autoStart = false});

  static bool requestSharedMatch() {
    final state = sharedKey.currentState;
    if (state is _MatchResultsPageState) {
      state._requestMatchesFromExternal();
      return true;
    }
    return false;
  }

  @override
  State<MatchResultsPage> createState() => _MatchResultsPageState();
}

class _MatchResultsPageState extends State<MatchResultsPage> {
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();

  String? _userId;
  bool _isLoading = true;
  bool _isMatching = false;
  bool _shouldMatchWhenReady = false;
  List<MatchCandidate> _matches = [];
  final Map<String, String> _decisions = {};
  final Set<String> _pendingActions = {};

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() => _isLoading = false);
      _showError('需要先登入，AI 才能幫你校準配對。');
      return;
    }
    setState(() {
      _userId = user.$id;
      _isLoading = false;
    });
    if (widget.autoStart || _shouldMatchWhenReady) {
      _shouldMatchWhenReady = false;
      await _requestMatches();
    }
  }

  void _requestMatchesFromExternal() {
    if (_userId == null || _isLoading) {
      _shouldMatchWhenReady = true;
      return;
    }
    _requestMatches();
  }

  Future<void> _requestMatches() async {
    final userId = _userId;
    if (userId == null || _isMatching) return;
    setState(() {
      _isMatching = true;
      _matches = [];
      _decisions.clear();
    });
    try {
      final matches = await _matchmakingService.requestMatches(userId);
      if (!mounted) return;
      setState(() => _matches = matches);
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isMatching = false);
    }
  }

  Future<void> _respond(
    MatchCandidate candidate,
    bool accepted, {
    List<String> explicitReasons = const [],
  }) async {
    final userId = _userId;
    if (userId == null) return;
    setState(() => _pendingActions.add(candidate.matchId));
    try {
      if (accepted) {
        await _matchmakingService.acceptMatch(
          userId: userId,
          matchId: candidate.matchId,
        );
      } else {
        await _matchmakingService.declineMatch(
          userId: userId,
          matchId: candidate.matchId,
          explicitReasons: explicitReasons,
        );
      }
      if (!mounted) return;
      setState(() {
        _decisions[candidate.matchId] = accepted ? '邀請已送出' : '已婉拒';
      });
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _pendingActions.remove(candidate.matchId));
    }
  }

  Future<List<String>?> _showDeclineReasonDialog(MatchCandidate candidate) {
    final options = candidate.distinctiveTags.isNotEmpty
        ? candidate.distinctiveTags
        : const ['節奏暫時不太合', '想再看看其他頻率', '現在還沒有心動感'];
    final selectedReasons = <String>{};

    return showDialog<List<String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (stateContext, setDialogState) {
            return AlertDialog(
              title: const Text('幫 AI 記住這次感覺'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('選幾個原因，下一次推薦會更靠近你。'),
                  const SizedBox(height: 12),
                  ...options.map(
                    (reason) => CheckboxListTile(
                      value: selectedReasons.contains(reason),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(reason),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selectedReasons.add(reason);
                          } else {
                            selectedReasons.remove(reason);
                          }
                        });
                      },
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                ElevatedButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, selectedReasons.toList()),
                  child: const Text('送出'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _requestMatches,
                  color: DreamyColors.accent,
                  backgroundColor: DreamyColors.indigo,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 76, 16, 108),
                    children: [
                      Text(
                        'AI 正在替你揭開今晚的頻率',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '不是越多人越好，是要剛好有人接得住你。',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 22),
                      if (_isMatching) _buildMatchingState(),
                      if (!_isMatching && _matches.isEmpty) _buildEmptyState(),
                      if (!_isMatching)
                        ..._matches.asMap().entries.map(
                          (entry) => Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: MatchRevealCard(
                              candidate: entry.value,
                              index: entry.key,
                              decision: _decisions[entry.value.matchId],
                              isPending: _pendingActions.contains(
                                entry.value.matchId,
                              ),
                              onDecline: () async {
                                final reasons = await _showDeclineReasonDialog(
                                  entry.value,
                                );
                                if (reasons != null) {
                                  await _respond(
                                    entry.value,
                                    false,
                                    explicitReasons: reasons,
                                  );
                                }
                              },
                              onAccept: () => _respond(entry.value, true),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildMatchingState() {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.50,
      child: const Center(
        child: GlassCard(
          radius: 28,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlowAvatar(
                size: 72,
                fallbackIcon: Icons.auto_awesome,
                glowColor: DreamyColors.accent,
              ),
              SizedBox(height: 18),
              TypingIndicator(label: 'AI 正在掃描同頻的人'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.55,
      child: DreamyEmptyState(
        icon: Icons.nights_stay,
        title: '今晚還沒遇到同頻的人',
        message: '和 Match Maker 再聊三句，AI 會幫你重新校準頻率。',
        actionLabel: '重新校準',
        onAction: _requestMatches,
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _matchmakingService.dispose();
    super.dispose();
  }
}
