import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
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
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadAnalysis,
            color: DreamyColors.brand(context),
            backgroundColor: DreamyColors.surface2(context),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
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
                  onTap: () => _openPage(const MatchChatPage()),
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
              setDialogState(() => isPending = true);
              final response = await _respondToInvitation(invitation, accepted);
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
    bool accepted,
  ) async {
    final userId = _userId;
    if (userId == null) return null;
    setState(() => _pendingInvitationActions.add(invitation.matchId));
    try {
      MatchActionResponse response;
      if (accepted) {
        response = await _matchmakingService.acceptMatch(
          userId: userId,
          matchId: invitation.matchId,
        );
      } else {
        await _matchmakingService.declineMatch(
          userId: userId,
          matchId: invitation.matchId,
        );
        response = const MatchActionResponse(
          status: 'success',
          newStatus: 'declined',
        );
      }
      if (!mounted) return response;
      setState(() {
        _invitations = _invitations
            .where((item) => item.matchId != invitation.matchId)
            .toList();
      });
      return response;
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
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const VibeTag('AI Profile', icon: Icons.bubble_chart),
              const Spacer(),
              if (_isLoadingAnalysis)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('我們對你的了解', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            _analysis.currentContext.isEmpty
                ? 'AI 還在讀懂你最近的狀態。'
                : _analysis.currentContext,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (_analysis.profileMemories.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _analysis.profileMemories
                  .take(8)
                  .map((memory) => VibeTag(_memoryTagLabel(memory)))
                  .toList(),
            ),
          ],
          const SizedBox(height: 16),
          if (tags.isEmpty)
            Text(
              activeSummary.isEmpty ? '再聊幾句，這裡會長出更準的個性線索。' : activeSummary,
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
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
    super.dispose();
  }
}
