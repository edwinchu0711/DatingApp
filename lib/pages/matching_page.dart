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
import 'personality_chat_page.dart';

class MatchingPage extends StatefulWidget {
  const MatchingPage({super.key});

  @override
  State<MatchingPage> createState() => _MatchingPageState();
}

class _MatchingPageState extends State<MatchingPage> {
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

  @override
  void initState() {
    super.initState();
    _loadAnalysis();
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
              const SizedBox(height: 14),
              _buildEntranceCard(
                icon: Icons.psychology_alt_outlined,
                title: '讓阿月更懂你',
                subtitle: '慢慢認識你',
                onTap: () => _openPage(const PersonalityChatPage()),
              ),
              if (!_isLoadingAnalysis && _invitations.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildInvitationSection(),
              ],
              const SizedBox(height: 28),
              _buildProfileSummary(),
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

  // Ethereal Drift 1:1 layout (Discover mockup): full-bleed background with
  // floating glass header, bottom gradient overlay, two entrance cards stacked
  // as glass chips, and profile summary card.
  Widget _buildDrift(BuildContext context) {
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
              16,
              kDriftContainerPaddingMobile,
              108,
            ),
            children: [
              // Floating glass header (centered without bell button).
              Center(
                child: ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    colors: [
                      DreamyColors.brand(context),
                      DreamyColors.tertiary(context),
                    ],
                  ).createShader(bounds),
                  child: const Text(
                    '心動對頻',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _buildOtterHeroBanner(),
              const SizedBox(height: 14),
              _buildDriftEntrance(
                title: '找阿月配對',
                subtitle: '聊聊你的此刻',
                tagText: '即刻對頻',
                onTap: _openAiChat,
              ),
              const SizedBox(height: 10),
              _buildDriftEntrance(
                title: '讓阿月更懂你',
                subtitle: '慢慢認識你的特質',
                tagText: '深度剖析',
                onTap: () => _openPage(const PersonalityChatPage()),
              ),
              if (!_isLoadingAnalysis && _invitations.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildDriftInvitations(),
              ],
              const SizedBox(height: 16),
              _buildDriftProfileSummary(),
              if (!_isLoadingAnalysis &&
                  _analysis.optimizationItems.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildDriftOptimization(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOtterHeroBanner() {
    final tokens = OtterTokens.of(context);
    return DriftCard(
      radius: kDriftRadiusLg,
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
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
                const SizedBox(height: 8),
                Text(
                  '探索專屬於你的心動脈絡',
                  style: TextStyle(
                    color: DreamyColors.textPrimaryColor(context),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '暢聊近況或深度解構，阿月隨時為你尋找靈魂對頻對象。',
                  style: TextStyle(
                    color: DreamyColors.textSubColor(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 82,
            child: Image.asset(kOtterMascot2Asset, fit: BoxFit.contain),
          ),
        ],
      ),
    );
  }

  Widget _buildDriftEntrance({
    required String title,
    required String subtitle,
    required String tagText,
    required VoidCallback onTap,
  }) {
    return PressableScale(
      onTap: onTap,
      pressedScale: 0.97,
      child: DriftCard(
        radius: kDriftRadiusLg,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 38,
              height: 38,
              child: Image.asset(kOtterMascot1Asset, fit: BoxFit.contain),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: DreamyColors.textPrimaryColor(context),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: DreamyColors.brand(
                            context,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tagText,
                          style: TextStyle(
                            color: DreamyColors.brand(context),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_rounded,
              color: DreamyColors.brand(context),
              size: 18,
            ),
          ],
        ),
      ),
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

  Widget _buildDriftProfileSummary() {
    final activeSummary = _activeAnalysisSummary;
    final tags = _keywordsFromText(activeSummary).take(8).toList();

    return DriftCard(
      radius: kDriftRadiusLg,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: DreamyColors.primaryContainer(context),
                  borderRadius: BorderRadius.circular(kDriftRadiusFull),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bubble_chart,
                      size: 9,
                      color: DreamyColors.onPrimaryContainer(context),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'AI PROFILE',
                      style: TextStyle(
                        color: DreamyColors.onPrimaryContainer(context),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (_isLoadingAnalysis)
                const AppLoadingIndicator(size: 20, showQuotes: false),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '我們對你的了解',
            style: TextStyle(
              color: DreamyColors.textPrimaryColor(context),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _analysis.currentContext.isEmpty
                ? 'AI 還在讀懂你最近的狀態。'
                : _analysis.currentContext,
            style: TextStyle(
              color: DreamyColors.textSubColor(context),
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 1.35,
            ),
          ),
          if (_analysis.profileMemories.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _analysis.profileMemories
                  .take(8)
                  .map((memory) => DriftInterestChip(_memoryTagLabel(memory)))
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          if (tags.isEmpty)
            Text(
              activeSummary.isEmpty ? '再聊幾句，這裡會長出更準的個性線索。' : activeSummary,
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: 13,
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags.map((tag) => DriftInterestChip('#$tag')).toList(),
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

  Widget _buildProfileSummary() {
    final activeSummary = _activeAnalysisSummary;
    final tags = _keywordsFromText(activeSummary).take(8).toList();

    return GlassCard(
      radius: 28,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const VibeTag('AI Profile', icon: Icons.bubble_chart),
              const Spacer(),
              if (_isLoadingAnalysis)
                const AppLoadingIndicator(size: 20, showQuotes: false),
            ],
          ),
          const SizedBox(height: 10),
          Text('我們對你的了解', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            _analysis.currentContext.isEmpty
                ? 'AI 還在讀懂你最近的狀態。'
                : _analysis.currentContext,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (_analysis.profileMemories.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _analysis.profileMemories
                  .take(8)
                  .map((memory) => VibeTag(_memoryTagLabel(memory)))
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          if (tags.isEmpty)
            Text(
              activeSummary.isEmpty ? '再聊幾句，這裡會長出更準的個性線索。' : activeSummary,
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags.map((tag) => VibeTag('#$tag')).toList(),
            ),
        ],
      ),
    );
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

  String _memoryTagLabel(ProfileMemoryItem memory) {
    final label = memory.label.trim();
    switch (memory.stance) {
      case 'dislike':
        return '不喜歡 $label';
      case 'avoid':
        return '避開 $label';
      case 'require':
        return '需要 $label';
      default:
        return label;
    }
  }

  List<String> _keywordsFromText(String text) {
    if (text.trim().isEmpty || text.contains('AI 還在學習')) return const [];
    final source = text.toLowerCase();
    final found = <String>[];

    void addTag(String raw) {
      final tag = _normalizeTag(raw);
      if (tag.length >= 2 && tag.length <= 10 && !found.contains(tag)) {
        found.add(tag);
      }
    }

    const vibeRules = <String, List<String>>{
      '愛自由': ['自由', '自主', '獨立', '空間', '不受拘束'],
      '喜歡新鮮感': ['新鮮', '探索', '冒險', '好奇', '體驗', '旅行', '嘗試', '變化'],
      '很有行動力': ['行動', '主動', '果斷', '執行', '效率', '衝勁'],
      '有自己的節奏': ['節奏', '慢熟', '安穩', '穩定', '舒服', '自在'],
      '重視安全感': ['安全感', '信任', '承諾', '可靠', '陪伴'],
      '願意照顧人': ['照顧', '溫柔', '同理', '傾聽', '體貼', '關心'],
      '腦袋很清楚': ['理性', '邏輯', '分析', '冷靜', '規劃', '目標'],
      '跟著感覺走': ['感性', '浪漫', '直覺', '情緒', '感覺'],
      '對人很熱情': ['外向', '開朗', '活潑', '社交', '熱情'],
      '需要一點安靜': ['內向', '獨處', '安靜', '低調'],
      '對自己有要求': ['自律', '完美', '專注', '嚴謹', '責任', '成就'],
      '喜歡一起成長': ['成長', '學習', '未來', '進步', '目標感'],
      '容易快樂': ['快樂', '樂觀', '開心', '幽默'],
      '生活感很強': ['生活', '日常', '吃飯', '散步', '分享'],
      '想要好好聊': ['溝通', '聊天', '表達', '真誠', '誠實'],
    };

    for (final entry in vibeRules.entries) {
      if (entry.value.any(source.contains)) {
        addTag(entry.key);
      }
    }

    return found.take(8).toList();
  }

  String _normalizeTag(String tag) {
    return tag.replaceAll(RegExp(r'[#\s,，。]+'), '').trim();
  }

  String get _activeAnalysisSummary {
    final deep = _analysis.deepProfileSummary;
    if (deep.isNotEmpty && !deep.contains('AI 還在學習')) return deep;
    return _analysis.personalitySummary;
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
