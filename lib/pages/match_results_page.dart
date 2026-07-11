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
    setState(() => _isMatching = true);
    try {
      final matches = await _matchmakingService.requestMatches(userId);
      if (!mounted) return;
      if (matches.isEmpty) {
        _showError('目前沒有新的推薦。');
      } else {
        final candidate = await _withDisplayName(matches.first);
        if (!mounted) return;
        await _showMatchDialog(candidate);
      }
    } catch (e) {
      if (mounted) _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isMatching = false);
    }
  }

  Future<bool> _respond(
    MatchCandidate candidate,
    bool accepted, {
    List<String> explicitReasons = const [],
  }) async {
    final userId = _userId;
    if (userId == null) return false;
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
      return true;
    } catch (e) {
      if (mounted) _showError(e.toString());
      return false;
    }
  }

  Future<MatchCandidate> _withDisplayName(MatchCandidate candidate) async {
    if (candidate.displayName.trim().isNotEmpty) return candidate;
    try {
      final profile = await _authService.getUserProfile(candidate.userId);
      final name = profile.data['name']?.toString().trim();
      if (name != null && name.isNotEmpty) {
        return candidate.copyWith(displayName: name);
      }
    } catch (_) {
      // Some backend-only seed users do not have an Appwrite profile.
    }
    return candidate.copyWith(displayName: candidate.userId);
  }

  Future<void> _showMatchDialog(MatchCandidate candidate) {
    var isPending = false;
    String? decision;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (stateContext, setDialogState) {
            Future<void> respond(bool accepted) async {
              if (isPending) return;
              setDialogState(() => isPending = true);
              final succeeded = await _respond(candidate, accepted);
              if (!mounted || !dialogContext.mounted) return;
              if (!succeeded) {
                setDialogState(() => isPending = false);
                return;
              }
              setDialogState(() {
                decision = accepted ? '邀請已送出' : '已婉拒';
                isPending = false;
              });
              await Future<void>.delayed(const Duration(milliseconds: 450));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            }

            return Dialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 24,
              ),
              backgroundColor: Colors.transparent,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 360,
                    maxHeight: MediaQuery.of(stateContext).size.height * 0.78,
                  ),
                  child: SingleChildScrollView(
                    child: MatchRevealCard(
                      candidate: candidate,
                      index: 0,
                      decision: decision,
                      isPending: isPending,
                      onDecline: () => respond(false),
                      onAccept: () => respond(true),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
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
