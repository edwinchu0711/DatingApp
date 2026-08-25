import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth_service.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/matchmaking_api_service.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/decline_reason_dialog.dart';
import 'chat_room_page.dart';
import 'match_chat_page.dart';

class MatchingPage extends StatefulWidget {
  const MatchingPage({super.key});

  @override
  State<MatchingPage> createState() => _MatchingPageState();
}

class _MatchingPageState extends State<MatchingPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radarController;
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();

  MatchingAnalysis _analysis = const MatchingAnalysis(
    currentContext: '',
    personalitySummary: '和 AI 多聊一點，就會慢慢整理出你的個性線索',
    deepProfileSummary: '',
    optimizationItems: [],
    isBigFiveComplete: false,
    proactiveFrequency: 'none',
  );
  String? _userId;
  List<MatchInvitation> _invitations = [];
  Map<String, String> _invitationDisplayNames = {};
  final Set<String> _pendingInvitationActions = {};
  bool _isLoadingAnalysis = true;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..repeat();
    _loadAnalysis();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion == _reduceMotion) return;

    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _radarController
        ..stop()
        ..value = 0.16;
    } else if (!_radarController.isAnimating) {
      _radarController.repeat();
    }
  }

  Future<void> _loadAnalysis() async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() => _isLoadingAnalysis = false);
      return;
    }
    try {
      final analysis = await _matchmakingService.getMatchingAnalysis(user.$id);
      final invitations = await _matchmakingService.getNotifications(user.$id);
      final displayNames = <String, String>{};
      for (final invitation in invitations) {
        displayNames[invitation.fromUserId] = await _resolveDisplayName(
          invitation.fromUserId,
          invitation.fromUserName,
        );
      }
      if (!mounted) return;
      setState(() {
        _userId = user.$id;
        _analysis = analysis;
        _invitations = invitations;
        _invitationDisplayNames = displayNames;
        _isLoadingAnalysis = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingAnalysis = false);
      _showError(e.toString());
    }
  }

  Future<String> _resolveDisplayName(String userId, String backendName) async {
    final normalizedBackendName = backendName.trim();
    if (normalizedBackendName.isNotEmpty && normalizedBackendName != userId) {
      return normalizedBackendName;
    }
    try {
      final profile = await _authService.getUserProfile(userId);
      final profileName = profile.data['name']?.toString().trim();
      if (profileName != null && profileName.isNotEmpty) return profileName;
    } catch (_) {
      // Seed users can live only in the matching backend.
    }
    return normalizedBackendName.isNotEmpty ? normalizedBackendName : userId;
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.push<void>(context, _dreamRoute<void>(page));
    await _loadAnalysis();
  }

  /// Open 找阿月配對, defaulting to the AI room the user last chatted in
  /// (legacy room when they never opened another room or it was deleted).
  Future<void> _openAiChat() async {
    String? roomId;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('last_ai_room_${_userId ?? ''}');
      if (saved != null && saved.isNotEmpty && _userId != null) {
        final rooms = await _ayueV3Service.listAiRooms(_userId!);
        final stillExists = rooms.any(
          (room) => room['room_id']?.toString() == saved,
        );
        if (stillExists) roomId = saved;
      }
    } catch (_) {
      roomId = null;
    }
    await _openPage(MatchChatPage(aiRoomId: roomId));
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final offset = Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (DreamyColors.isEtherealDrift(context)) return _buildDrift(context);
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 108),
            children: [
              Text(
                '今晚想讓 AI 更懂哪一部分的你？',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 22),
              _buildEntranceCard(
                icon: Icons.auto_awesome,
                title: '找阿月配對',
                subtitle: '聊聊你的此刻',
                onTap: _openAiChat,
              ),
              if (!_isLoadingAnalysis && _invitations.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildInvitationSection(),
              ],
              const SizedBox(height: 28),
              if (!_isLoadingAnalysis &&
                  _analysis.optimizationItems.isNotEmpty) ...[
                const SizedBox(height: 18),
                _buildOptimizationSection(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // 夜航圓月版面：移除「心動對頻」標題，上方內容置中，中央以大圓盤包住
  // 阿月圖，圓緣下方貼「找阿月」標籤，再以「找阿月配對」按鈕進入 AI 聊天。
  // 背景疊一層以圖為中心的動態雷達環，呼應「對頻」意象。
  Widget _buildDrift(BuildContext context) {
    final tokens = OtterTokens.of(context);
    final isDark = tokens.isDark;
    final tertiary = DreamyColors.tertiary(context);
    final radarSignal = isDark
        ? DreamyColors.tertiaryFixedDim(context)
        : tertiary;

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              kDriftContainerPaddingMobile,
              48,
              kDriftContainerPaddingMobile,
              120,
            ),
            children: [
              _buildAyueHero(context, tokens, isDark, tertiary, radarSignal),
              if (!_isLoadingAnalysis && _invitations.isNotEmpty) ...[
                const SizedBox(height: 26),
                _buildDriftInvitations(),
              ],
              if (!_isLoadingAnalysis &&
                  _analysis.optimizationItems.isNotEmpty) ...[
                const SizedBox(height: 18),
                _buildDriftOptimization(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // 上方置中內容 + 中央大圓盤（阿月圖）+ 背景動態雷達環。
  Widget _buildAyueHero(
    BuildContext context,
    OtterTokens tokens,
    bool isDark,
    Color tertiary,
    Color radarSignal,
  ) {
    return Column(
      children: [
        // 阿月 AI 陪伴中 徽章
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: tokens.tertiaryContainer.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(kDriftRadiusFull),
          ),
          child: Text(
            '🦦 阿月 AI 陪伴中',
            style: TextStyle(
              color: tokens.onTertiaryContainer,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '探索專屬於你的心動脈絡',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(context),
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1.3,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '暢聊近況或深度解構，阿月隨時為你尋找靈魂對頻對象。',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: 12.5,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 36),
        // 中央大圓盤：背景動態雷達 + 圓盤包阿月圖 + 標籤
        SizedBox(
          key: const Key('matching_radar'),
          width: 268,
          height: 288,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 雷達掃描：以圓盤為中心持續繞圈
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _RadarSweepPainter(
                        progress: _radarController,
                        ringColor: tertiary.withValues(
                          alpha: isDark ? 0.3 : 0.34,
                        ),
                        sweepColor: tertiary.withValues(
                          alpha: isDark ? 0.3 : 0.25,
                        ),
                        signalColor: radarSignal.withValues(
                          alpha: isDark ? 0.95 : 0.9,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 圓盤本體（點擊進入找阿月配對聊天室）
              Semantics(
                button: true,
                label: '找阿月配對',
                hint: '開啟阿月聊天室，探索同頻對象',
                child: PressableScale(
                  onTap: _openAiChat,
                  pressedScale: 0.95,
                  child: Container(
                    width: 176,
                    height: 176,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.36, -0.32),
                        colors: isDark
                            ? [const Color(0xFF3A4256), const Color(0xFF10141F)]
                            : [
                                const Color(0xFFFFFDFA),
                                const Color(0xFFFFF1E4),
                              ],
                      ),
                      border: Border.all(
                        color: tertiary.withValues(alpha: 0.5),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: tertiary.withValues(alpha: 0.32),
                          blurRadius: 34,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Image.asset(
                        kOtterMascot2Asset,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),
              // 找阿月 標籤（貼在圓緣下方，淡色玻璃感）
              Positioned(
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kDriftRadiusFull),
                    color: tokens.surfaceContainerHighest.withValues(
                      alpha: isDark ? 0.55 : 0.7,
                    ),
                    border: Border.all(
                      color: tertiary.withValues(alpha: 0.35),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: tertiary.withValues(alpha: 0.2),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Text(
                    '找 阿 月',
                    style: TextStyle(
                      color: DreamyColors.textPrimaryColor(context),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDriftInvitations() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '收到的配對邀請',
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.05,
          ),
        ),
        const SizedBox(height: kDriftStackGapSm),
        ..._invitations.asMap().entries.map(
          (entry) => Padding(
            padding: const EdgeInsets.only(bottom: kDriftStackGapSm),
            child: _buildDriftInvitationBar(entry.value),
          ),
        ),
      ],
    );
  }

  Widget _buildDriftInvitationBar(MatchInvitation invitation) {
    final name =
        _invitationDisplayNames[invitation.fromUserId] ??
        invitation.fromUserName.trim();
    final displayName = name.isNotEmpty ? name : invitation.fromUserId;
    final isPending = _pendingInvitationActions.contains(invitation.matchId);
    final tags = invitation.distinctiveTags.take(2).toList();

    return DriftCard(
      radius: kDriftRadiusLg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: isPending
          ? null
          : () => _showInvitationDialog(
              invitation,
              _invitations.indexOf(invitation),
            ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.bottomLeft,
                end: Alignment.topRight,
                colors: [
                  DreamyColors.tertiaryContainer(context),
                  DreamyColors.tertiaryFixedDim(context),
                ],
              ),
            ),
            child: const Icon(Icons.favorite, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  invitation.receiverReason.isNotEmpty
                      ? invitation.receiverReason
                      : '有人想和你聊聊。',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: DreamyColors.textSubColor(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: tags
                        .map((tag) => DriftInterestChip(tag))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          isPending
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: DreamyColors.brand(context),
                  ),
                )
              : Icon(
                  Icons.chevron_right_rounded,
                  color: DreamyColors.brand(context),
                ),
        ],
      ),
    );
  }

  Widget _buildDriftOptimization() {
    if (_isLoadingAnalysis) {
      return DriftCard(
        radius: kDriftRadiusLg,
        padding: const EdgeInsets.all(20),
        child: const Center(child: TypingIndicator(label: 'AI 正在調整推薦')),
      );
    }
    if (_analysis.optimizationItems.isEmpty) return const SizedBox.shrink();

    return DriftCard(
      radius: kDriftRadiusLg,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '讓推薦更準一點',
            style: TextStyle(
              color: DreamyColors.textPrimaryColor(context),
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ..._analysis.optimizationItems.map(_buildDriftOptimizationItem),
        ],
      ),
    );
  }

  Widget _buildDriftOptimizationItem(OptimizationItem item) {
    final title = item.trait.isEmpty ? '新的偏好線索' : item.trait;
    final reason = item.reason.isEmpty ? '和阿月多聊一點，推薦會更貼近你。' : item.reason;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.auto_awesome,
            color: DreamyColors.brand(context),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$title：$reason',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntranceCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Row(
        children: [
          GlowAvatar(
            size: 58,
            fallbackIcon: icon,
            glowColor: DreamyColors.primary,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeInOut,
            builder: (context, value, child) {
              return Transform.translate(
                offset: Offset(3 * (value - 0.5), 0),
                child: child,
              );
            },
            child: Icon(
              Icons.arrow_forward_rounded,
              color: DreamyColors.brand(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvitationSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('收到的配對邀請', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        ..._invitations.asMap().entries.map(
          (entry) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildInvitationBar(entry.value, entry.key),
          ),
        ),
      ],
    );
  }

  Widget _buildInvitationBar(MatchInvitation invitation, int index) {
    final name =
        _invitationDisplayNames[invitation.fromUserId] ??
        invitation.fromUserName.trim();
    final displayName = name.isNotEmpty ? name : invitation.fromUserId;
    final isPending = _pendingInvitationActions.contains(invitation.matchId);
    final tags = invitation.distinctiveTags.take(2).toList();

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onTap: isPending ? null : () => _showInvitationDialog(invitation, index),
      child: Row(
        children: [
          const GlowAvatar(
            size: 42,
            fallbackIcon: Icons.favorite,
            glowColor: DreamyColors.accent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  invitation.receiverReason.isNotEmpty
                      ? invitation.receiverReason
                      : '有人想和你聊聊。',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: tags.map((tag) => VibeTag(tag)).toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          isPending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(
                  Icons.chevron_right_rounded,
                  color: DreamyColors.accent,
                ),
        ],
      ),
    );
  }

  Future<void> _showInvitationDialog(MatchInvitation invitation, int index) {
    var isPending = false;
    String? decision;
    final candidate = _candidateFromInvitation(invitation);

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
                  reasons: invitation.distinctiveTags.isNotEmpty
                      ? invitation.distinctiveTags
                      : [invitation.context],
                );
                if (reasons == null || !dialogContext.mounted) return;
                explicitReasons = reasons;
              }
              setDialogState(() => isPending = true);
              final response = await _respondToInvitation(
                invitation,
                accepted,
                explicitReasons: explicitReasons,
              );
              if (!mounted || !dialogContext.mounted) return;
              if (response == null) {
                setDialogState(() => isPending = false);
                return;
              }
              final shouldOpenChat = accepted && response.isAccepted;
              setDialogState(() {
                decision = accepted ? '已接受邀請' : '已婉拒';
                isPending = false;
              });
              await Future<void>.delayed(const Duration(milliseconds: 450));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (shouldOpenChat && mounted) {
                await _openAcceptedChat(invitation, response);
              }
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
                      index: index,
                      decision: decision,
                      isPending: isPending,
                      acceptLabel: '接受邀請',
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

  MatchCandidate _candidateFromInvitation(MatchInvitation invitation) {
    final name =
        _invitationDisplayNames[invitation.fromUserId] ??
        invitation.fromUserName.trim();
    return MatchCandidate(
      matchId: invitation.matchId,
      userId: invitation.fromUserId,
      displayName: name.isNotEmpty ? name : invitation.fromUserId,
      contrastLabel: invitation.context.isNotEmpty
          ? invitation.context
          : invitation.bigFiveSummary,
      recommendationReason: invitation.receiverReason.isNotEmpty
          ? invitation.receiverReason
          : invitation.reason,
      distinctiveTags: invitation.distinctiveTags,
    );
  }

  Future<MatchActionResponse?> _respondToInvitation(
    MatchInvitation invitation,
    bool accepted, {
    List<String> explicitReasons = const [],
  }) async {
    final userId = _userId;
    if (userId == null) return null;
    setState(() => _pendingInvitationActions.add(invitation.matchId));
    try {
      final decision = await _ayueV3Service.decideMatch(
        userId: userId,
        matchId: invitation.matchId,
        action: accepted ? 'accept' : 'decline',
        expectedStatus: 'pending',
        explicitReasons: explicitReasons,
      );
      final response = MatchActionResponse(
        status: decision.status,
        newStatus: decision.newStatus,
        otherId: decision.otherId,
        otherName: decision.otherName,
      );
      if (!mounted) return response;
      setState(() {
        _invitations = _invitations
            .where((item) => item.matchId != invitation.matchId)
            .toList();
      });
      return response;
    } on AyueV3ApiException catch (error) {
      if (error.isStaleMatchDecision) {
        await _loadAnalysis();
        if (mounted) _showError('配對狀態已同步，剛才的操作沒有自動重送。');
      } else if (mounted) {
        _showError(error.toString());
      }
      return null;
    } catch (e) {
      if (mounted) _showError(e.toString());
      return null;
    } finally {
      if (mounted) {
        setState(() => _pendingInvitationActions.remove(invitation.matchId));
      }
    }
  }

  Future<void> _openAcceptedChat(
    MatchInvitation invitation,
    MatchActionResponse response,
  ) async {
    final currentUserId = _userId;
    if (currentUserId == null) return;

    final otherId = response.otherId.isNotEmpty
        ? response.otherId
        : invitation.fromUserId;
    var otherName = response.otherName.trim().isNotEmpty
        ? response.otherName.trim()
        : (_invitationDisplayNames[otherId] ?? invitation.fromUserName).trim();
    String? photoId;

    try {
      final profile = await _authService.getUserProfile(otherId);
      final profileName = profile.data['name']?.toString().trim();
      final profilePhotoId = profile.data['photo_id']?.toString().trim();
      if (profileName != null && profileName.isNotEmpty) {
        otherName = profileName;
      }
      if (profilePhotoId != null && profilePhotoId.isNotEmpty) {
        photoId = profilePhotoId;
      }
    } catch (_) {
      // Seed users can live only in the matching backend.
    }

    if (!mounted) return;
    await Navigator.push<void>(
      context,
      _dreamRoute<void>(
        ChatRoomPage(
          currentUserId: currentUserId,
          otherUserId: otherId,
          otherUserName: otherName.isNotEmpty ? otherName : otherId,
          otherUserPhotoId: photoId,
        ),
      ),
    );
    if (mounted) await _loadAnalysis();
  }

  Widget _buildOptimizationSection() {
    if (_isLoadingAnalysis) {
      return const GlassCard(
        child: Center(child: TypingIndicator(label: 'AI 正在調整推薦')),
      );
    }

    if (_analysis.optimizationItems.isEmpty) {
      return const SizedBox.shrink();
    }

    return GlassCard(
      radius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('讓推薦更準一點', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ..._analysis.optimizationItems.map(_buildOptimizationItem),
        ],
      ),
    );
  }

  Widget _buildOptimizationItem(OptimizationItem item) {
    final title = item.trait.isEmpty ? '新的偏好線索' : item.trait;
    final reason = item.reason.isEmpty ? '和阿月多聊一點，推薦會更貼近你。' : item.reason;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.auto_awesome, color: DreamyColors.accent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$title：$reason',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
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
    _radarController.dispose();
    _matchmakingService.dispose();
    _ayueV3Service.dispose();
    super.dispose();
  }
}

/// 以畫布中心為圓心、持續旋轉的雷達掃描背景。
///
/// 畫三圈同心環 + 一道從圓心向外的掃描扇面，扇面隨 [progress] 動畫旋轉，
/// 疊在阿月圓盤後方，呼應「對頻」意象。中心留空讓圓盤蓋住。
class _RadarSweepPainter extends CustomPainter {
  final Animation<double> progress;
  final Color ringColor;
  final Color sweepColor;
  final Color signalColor;

  _RadarSweepPainter({
    required this.progress,
    required this.ringColor,
    required this.sweepColor,
    required this.signalColor,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) / 2 - 4;
    final innerRadius = maxRadius * 0.68;
    final phase = progress.value * 2 * math.pi;

    // 三圈同心環會以錯開的節奏微微呼吸，避免畫面顯得機械。
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final radii = [maxRadius, maxRadius * 0.82, maxRadius * 0.68];
    for (var index = 0; index < radii.length; index++) {
      final pulse = 0.72 + 0.28 * math.sin(phase - index * 0.85).abs();
      ringPaint.color = ringColor.withValues(alpha: ringColor.a * pulse);
      final r = radii[index];
      canvas.drawCircle(center, r, ringPaint);
    }

    // 十字基準線限制在雷達圓內，中心區域由阿月圓盤遮住。
    final crossPaint = Paint()
      ..color = ringColor.withValues(alpha: ringColor.a * 0.52)
      ..strokeWidth = 0.8;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: maxRadius)),
    );
    canvas.drawLine(
      Offset(center.dx - maxRadius, center.dy),
      Offset(center.dx + maxRadius, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - maxRadius),
      Offset(center.dx, center.dy + maxRadius),
      crossPaint,
    );
    canvas.restore();

    // 掃描扇面：透明尾跡跟著亮色掃描線，以動畫角度持續旋轉。
    const sweepSpan = math.pi * 0.42;
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        center: Alignment.center,
        startAngle: -sweepSpan,
        endAngle: 0,
        colors: [sweepColor.withValues(alpha: 0), sweepColor],
      ).createShader(Rect.fromCircle(center: center, radius: maxRadius));
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(phase);
    final sweepPath = Path()
      ..moveTo(
        innerRadius * math.cos(-sweepSpan),
        innerRadius * math.sin(-sweepSpan),
      )
      ..arcTo(
        Rect.fromCircle(center: Offset.zero, radius: maxRadius),
        -sweepSpan,
        sweepSpan,
        false,
      )
      ..lineTo(innerRadius, 0)
      ..arcTo(
        Rect.fromCircle(center: Offset.zero, radius: innerRadius),
        0,
        -sweepSpan,
        false,
      )
      ..close();
    canvas.drawPath(sweepPath, sweepPaint);
    final beamPaint = Paint()
      ..color = signalColor.withValues(alpha: signalColor.a * 0.7)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(innerRadius, 0), Offset(maxRadius, 0), beamPaint);
    canvas.restore();

    // 三個固定心動訊號在掃描經過時依序亮起。
    const signals = [
      (angle: -0.72, radius: 0.9, delay: 0.0, size: 8.0),
      (angle: 2.52, radius: 0.88, delay: 0.38, size: 7.0),
      (angle: -2.72, radius: 0.74, delay: 0.7, size: 6.0),
    ];
    for (final signal in signals) {
      final signalCenter =
          center +
          Offset(
            math.cos(signal.angle) * maxRadius * signal.radius,
            math.sin(signal.angle) * maxRadius * signal.radius,
          );
      final pulse =
          0.5 + 0.5 * math.sin(phase * 2 - signal.delay * 2 * math.pi).abs();
      _drawHeartSignal(
        canvas,
        signalCenter,
        signal.size * (0.88 + pulse * 0.22),
        pulse,
      );
    }
  }

  void _drawHeartSignal(
    Canvas canvas,
    Offset center,
    double size,
    double pulse,
  ) {
    final glowPaint = Paint()
      ..color = signalColor.withValues(alpha: signalColor.a * 0.18 * pulse)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawCircle(center, size * 1.35, glowPaint);

    final heart = Path()
      ..moveTo(center.dx, center.dy + size * 0.72)
      ..cubicTo(
        center.dx - size * 1.25,
        center.dy,
        center.dx - size * 0.72,
        center.dy - size * 0.88,
        center.dx,
        center.dy - size * 0.28,
      )
      ..cubicTo(
        center.dx + size * 0.72,
        center.dy - size * 0.88,
        center.dx + size * 1.25,
        center.dy,
        center.dx,
        center.dy + size * 0.72,
      )
      ..close();
    canvas.drawPath(
      heart,
      Paint()
        ..color = signalColor.withValues(
          alpha: signalColor.a * (0.56 + pulse * 0.44),
        ),
    );
  }

  @override
  bool shouldRepaint(_RadarSweepPainter old) =>
      old.progress != progress ||
      old.ringColor != ringColor ||
      old.sweepColor != sweepColor ||
      old.signalColor != signalColor;
}
