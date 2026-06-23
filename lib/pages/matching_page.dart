import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/matchmaking_api_service.dart';
import '../widgets/custom_widgets.dart';
import 'match_chat_page.dart';
import 'personality_chat_page.dart';

class MatchingPage extends StatefulWidget {
  final VoidCallback? onOpenMatchResults;

  const MatchingPage({super.key, this.onOpenMatchResults});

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
      if (!mounted) return;
      setState(() {
        _analysis = analysis;
        _isLoadingAnalysis = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingAnalysis = false);
      _showError(e.toString());
    }
  }

  Future<void> _openPage(Widget page) async {
    final shouldOpenResults = await Navigator.push<bool>(
      context,
      _dreamRoute<bool>(page),
    );
    await _loadAnalysis();
    if (shouldOpenResults == true && mounted) {
      widget.onOpenMatchResults?.call();
    }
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
      extendBodyBehindAppBar: true,
      body: DreamyBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadAnalysis,
            color: DreamyColors.accent,
            backgroundColor: DreamyColors.indigo,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 108),
              children: [
                Text(
                  '今晚想讓 AI 更懂哪一部分的你？',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  '聊幾句就好，AI 會把情緒、節奏和喜歡的人慢慢校準。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 22),
                _buildEntranceCard(
                  icon: Icons.auto_awesome,
                  title: 'Match Maker',
                  subtitle: '和 AI 聊三句，找尋此刻最懂你的人',
                  onTap: () => _openPage(const MatchChatPage()),
                ),
                const SizedBox(height: 14),
                _buildEntranceCard(
                  icon: Icons.psychology_alt_outlined,
                  title: '讓 AI 更懂你',
                  subtitle: '讓 AI 更懂你的情緒、節奏與喜歡的人',
                  onTap: () => _openPage(const PersonalityChatPage()),
                ),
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
            child: const Icon(
              Icons.arrow_forward_rounded,
              color: DreamyColors.accent,
            ),
          ),
        ],
      ),
    );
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
    final reason = item.reason.isEmpty
        ? '和 Match Maker 多聊一點，AI 會更知道怎麼推薦。'
        : item.reason;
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
