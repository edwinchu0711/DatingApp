import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/decline_reason_dialog.dart';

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
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();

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
      var status = await _ayueV3Service.requestMatchSearch(
        userId: userId,
        confirmed: false,
      );
      if (!mounted) return;
      if (status == 'awaiting_confirmation') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('開始配對搜尋？'),
            content: const Text('確認後，阿月才會開始替你尋找新的配對對象。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('先不要'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('開始搜尋'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (confirmed != true) {
          await _ayueV3Service.cancelMatchSearch(userId);
          return;
        }
        status = await _ayueV3Service.requestMatchSearch(
          userId: userId,
          confirmed: true,
        );
      }
      if (!mounted) return;
      if (status == 'already_active') {
        _showError('目前已有一段配對正在進行。');
      } else if (!{
        'queued',
        'already_queued',
        'already_searching',
      }.contains(status)) {
        _showError('目前無法開始新的牽線搜尋。');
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

  // Retained as rollback support for the pre-V3 immediate-result dialog.
  // ignore: unused_element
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

  // Retained as rollback support for the pre-V3 immediate-result dialog.
  // ignore: unused_element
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
              var explicitReasons = const <String>[];
              if (!accepted) {
                final reasons = await showDeclineReasonDialog(
                  dialogContext,
                  reasons: candidate.distinctiveTags.isNotEmpty
                      ? candidate.distinctiveTags
                      : [candidate.contrastLabel],
                );
                if (reasons == null || !dialogContext.mounted) return;
                explicitReasons = reasons;
              }
              setDialogState(() => isPending = true);
              final succeeded = await _respond(
                candidate,
                accepted,
                explicitReasons: explicitReasons,
              );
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

            if (DreamyColors.isEtherealDrift(stateContext)) {
              return _buildDriftMatchDialog(
                stateContext,
                candidate,
                decision,
                isPending,
                () => respond(false),
                () => respond(true),
              );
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

  // Ethereal Drift match celebration: blurred blobs + overlapping avatars
  // with pop-in animation + "It's a Match!" + two pill buttons.
  Widget _buildDriftMatchDialog(
    BuildContext context,
    MatchCandidate candidate,
    String? decision,
    bool isPending,
    VoidCallback onDecline,
    VoidCallback onAccept,
  ) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.zero,
      child: _DriftMatchCelebration(
        candidate: candidate,
        decision: decision,
        isPending: isPending,
        onDecline: onDecline,
        onAccept: onAccept,
      ),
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
    _ayueV3Service.dispose();
    super.dispose();
  }
}

// Ethereal Drift "It's a Match!" celebration: 3 drifting blurred blobs,
// two overlapping circular avatars with pop-in, title + subtitle, pill buttons.
class _DriftMatchCelebration extends StatefulWidget {
  final MatchCandidate candidate;
  final String? decision;
  final bool isPending;
  final VoidCallback onDecline;
  final VoidCallback onAccept;

  const _DriftMatchCelebration({
    required this.candidate,
    required this.decision,
    required this.isPending,
    required this.onDecline,
    required this.onAccept,
  });

  @override
  State<_DriftMatchCelebration> createState() => _DriftMatchCelebrationState();
}

class _DriftMatchCelebrationState extends State<_DriftMatchCelebration>
    with TickerProviderStateMixin {
  late final AnimationController _blobController;
  late final AnimationController _popController;
  late final AnimationController _fadeController;

  @override
  void initState() {
    super.initState();
    _blobController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat(reverse: true);
    _popController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..forward();
  }

  @override
  void dispose() {
    _blobController.dispose();
    _popController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.candidate.displayName.trim().isNotEmpty
        ? widget.candidate.displayName
        : widget.candidate.userId;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DreamyBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kDriftContainerPaddingMobile,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Two overlapping avatars with pop-in.
                  SizedBox(
                    height: 192,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          child: ScaleTransition(
                            scale: Tween(begin: 0.8, end: 1.0).animate(
                              CurvedAnimation(
                                parent: _popController,
                                curve: Curves.easeOutBack,
                              ),
                            ),
                            child: _avatar(widget.candidate.userId),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 16,
                          child: ScaleTransition(
                            scale: Tween(begin: 0.8, end: 1.0).animate(
                              CurvedAnimation(
                                parent: _popController,
                                curve: const Interval(
                                  0.2,
                                  1.0,
                                  curve: Curves.easeOutBack,
                                ),
                              ),
                            ),
                            child: _avatar(name),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kDriftStackGapLg),
                  // Title + subtitle fade-up.
                  FadeTransition(
                    opacity: _fadeController,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.3),
                        end: Offset.zero,
                      ).animate(_fadeController),
                      child: Column(
                        children: [
                          Text(
                            "It's a Match!",
                            style: TextStyle(
                              color: DreamyColors.brand(context),
                              fontSize: AppFontSize.large,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.02,
                            ),
                          ),
                          const SizedBox(height: kDriftStackGapSm),
                          Text(
                            '你和 $name 互相喜歡。星辰對齊了。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: DreamyColors.textSubColor(context),
                              fontSize: AppFontSize.large,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: kDriftSectionMargin),
                  if (widget.decision != null)
                    DriftGlassChip(
                      widget.decision!,
                      icon: Icons.check_circle,
                      filled: true,
                    )
                  else if (widget.isPending)
                    const Center(child: TypingIndicator(label: '正在把心意送出去'))
                  else
                    Column(
                      children: [
                        DriftGlassButton(
                          onTap: widget.onAccept,
                          filled: true,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.chat_bubble, size: 20),
                              SizedBox(width: 8),
                              Text('送出訊息'),
                            ],
                          ),
                        ),
                        const SizedBox(height: kDriftStackGapSm),
                        DriftGlassButton(
                          onTap: widget.onDecline,
                          filled: false,
                          child: const Text('繼續滑動'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ignore: unused_element
  Widget _blob({
    required Color color,
    required double size,
    double? top,
    double? bottom,
    double? left,
    double? right,
  }) {
    return Positioned(
      top: top,
      bottom: bottom,
      left: left,
      right: right,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: color, blurRadius: 80, spreadRadius: -10),
          ],
        ),
      ),
    );
  }

  Widget _avatar(String label) {
    return Container(
      width: 160,
      height: 160,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [
            DreamyColors.primaryContainer(context),
            DreamyColors.tertiaryContainer(context),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: OtterTokens.of(context).warmShadowStrong,
            blurRadius: 50,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      child: Center(
        child: Text(
          label.isNotEmpty ? label.substring(0, 1).toUpperCase() : '?',
          style: const TextStyle(
            color: Colors.white,
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
