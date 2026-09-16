import '../navigation/app_page_route.dart';
import 'package:dating_app/theme/app_typography.dart';
import '../services/app_session.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/auth_service.dart';
import '../services/app_data_coordinator.dart';
import '../services/ayue_v3_api_service.dart';
import '../services/app_voice/app_voice_interaction.dart';
import '../services/app_voice/app_voice_models.dart';
import '../services/app_voice/app_voice_surface.dart';
import '../services/matchmaking_api_service.dart';
import '../services/main_tab_snapshot_cache.dart';
import '../services/visible_refresh_controller.dart';
import '../theme/ethereal_drift_tokens.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/decline_reason_dialog.dart';
import 'chat_room_page.dart';
import 'match_chat_page.dart';
import 'match_hub_page.dart';

class _MatchingPageSnapshot {
  const _MatchingPageSnapshot({
    required this.analysis,
    required this.invitations,
    required this.invitationDisplayNames,
    required this.ayueUnreadCount,
    required this.hubPendingCount,
    required this.hubUnreadCount,
    required this.hubSupported,
    required this.pendingDates,
    required this.pendingDatesLoaded,
  });

  final MatchingAnalysis analysis;
  final List<MatchInvitation> invitations;
  final Map<String, String> invitationDisplayNames;
  final int ayueUnreadCount;
  final int hubPendingCount;
  final int hubUnreadCount;
  final bool hubSupported;
  final List<AyuePendingDate> pendingDates;
  final bool pendingDatesLoaded;
}

class MatchingPage extends StatefulWidget {
  const MatchingPage({super.key});

  @override
  State<MatchingPage> createState() => _MatchingPageState();
}

class _MatchingPageState extends State<MatchingPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _radarController;
  final AuthService _authService = AuthService();
  final MatchmakingApiService _matchmakingService = MatchmakingApiService();
  final AyueV3ApiService _ayueV3Service = AyueV3ApiService();
  late final Future<SharedPreferences> _preferencesFuture;

  MatchingAnalysis _analysis = const MatchingAnalysis(
    currentContext: '',
    personalitySummary: '和 阿月多聊一點，就會慢慢整理出你的個性線索',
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
  int _ayueUnreadCount = 0;
  int _hubPendingCount = 0;
  int _hubUnreadCount = 0;
  // A successful status response with no hub id means the server is an older
  // rollout (or has the feature flag disabled). Keep the old chat entry in
  // that case; a failed status read leaves this true so cached Hub content can
  // still be opened offline.
  bool _hubSupported = true;
  bool _hubSummaryInFlight = false;
  final int _sessionEpoch = AppSession.instance.epoch;
  final AppDataCoordinator _dataCoordinator = AppDataCoordinator.instance;
  StreamSubscription<AppDataUpdate>? _dataSubscription;

  // 「最近消息」：尚未確認的約會訊息（pending_partner 待回覆 / active 待確認）。
  List<AyuePendingDate> _pendingDates = const [];
  bool _isLoadingPendingDates = true;
  bool _pendingDatesRequestInFlight = false;
  late final VisibleRefreshController _pendingDatesRefresh;

  // 雷達常速/加速持續時間；長按圓盤時切到加速檔。
  static const Duration _radarDurationNormal = Duration(seconds: 5);
  static const Duration _radarDurationBoost = Duration(milliseconds: 1200);
  bool _isRadarBoosted = false;

  // 阿月圓盤按壓視覺狀態；長按放開時以這兩個 key 判斷手指是否仍在按鈕上。
  final GlobalKey _ayueCircleKey = GlobalKey();
  final GlobalKey _ayueLabelKey = GlobalKey();
  bool _ayuePressed = false;
  int? _ayuePointerId;
  Offset? _ayuePointerOrigin;
  bool _ayueLongPressRecognized = false;

  static const double _ayueTapDriftTolerance = kTouchSlop * 1.5;

  /// 判斷放開位置是否仍在「找阿月」按鈕（圓盤 + 標籤）範圍內。
  bool _isInsideAyueButton(Offset globalPosition) {
    final keys = [_ayueCircleKey, _ayueLabelKey];
    for (final key in keys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      final topLeft = box.localToGlobal(Offset.zero);
      final bottomRight = box.localToGlobal(
        Offset(box.size.width, box.size.height),
      );
      if (Rect.fromPoints(
        topLeft,
        bottomRight,
      ).inflate(10).contains(globalPosition)) {
        return true;
      }
    }
    return false;
  }

  void _onAyueTapUp() {
    // 同時恢復按壓動畫與導航，畫面切換不等待動畫或網路。
    if (mounted) setState(() => _ayuePressed = false);
    unawaited(_openAiChat());
  }

  void _onAyueTapCancel() {
    // 長按接管時不要解除按壓樣貌（避免按鈕在加速瞬間彈回）。
    if (_isRadarBoosted) return;
    if (mounted) setState(() => _ayuePressed = false);
  }

  void _onAyuePointerDown(PointerDownEvent event) {
    if (_ayuePointerId != null) return;
    _ayuePointerId = event.pointer;
    _ayuePointerOrigin = event.position;
    _ayueLongPressRecognized = false;
    if (mounted) setState(() => _ayuePressed = true);
  }

  void _onAyuePointerUp(PointerUpEvent event) {
    if (event.pointer != _ayuePointerId) return;
    final origin = _ayuePointerOrigin;
    final shouldOpen =
        !_ayueLongPressRecognized &&
        origin != null &&
        (event.position - origin).distance <= _ayueTapDriftTolerance;
    _resetAyuePointerState();
    if (mounted) setState(() => _ayuePressed = false);
    if (shouldOpen) unawaited(_openAiChat());
  }

  void _onAyuePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _ayuePointerId) return;
    _resetAyuePointerState();
    if (mounted) setState(() => _ayuePressed = false);
  }

  void _resetAyuePointerState() {
    _ayuePointerId = null;
    _ayuePointerOrigin = null;
    _ayueLongPressRecognized = false;
  }

  void _onAyueLongPressStart(LongPressStartDetails details) {
    _ayueLongPressRecognized = true;
    _setRadarBoost(true);
  }

  void _onAyueLongPressEnd(LongPressEndDetails details) {
    _setRadarBoost(false);
    final inside = _isInsideAyueButton(details.globalPosition);
    if (mounted) setState(() => _ayuePressed = false);
    if (inside) _openAiChat();
  }

  void _onAyueLongPressCancel() {
    _setRadarBoost(false);
    if (mounted) setState(() => _ayuePressed = false);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _preferencesFuture = SharedPreferences.getInstance();
    _radarController = AnimationController(
      vsync: this,
      duration: _radarDurationNormal,
    )..repeat();
    _pendingDatesRefresh = VisibleRefreshController(
      interval: const Duration(seconds: 5),
      onRefresh: _refreshVisibleSections,
    );
    _dataSubscription = _dataCoordinator.updates.listen(_onDataUpdate);
    _restoreSnapshot();
    unawaited(_loadAnalysis());
  }

  void _onDataUpdate(AppDataUpdate update) {
    final userId = _userId;
    if (!mounted ||
        userId == null ||
        update.ownerId != userId ||
        update.sessionEpoch != _sessionEpoch) {
      return;
    }
    final analysis = _dataCoordinator.analysisFor(userId);
    final invitations = _dataCoordinator.notificationsFor(userId);
    final rooms = _dataCoordinator.aiRoomsFor(userId);
    var changed = false;
    if (update.kind == AppDataKind.settings &&
        (analysis != null || invitations != null)) {
      setState(() {
        if (analysis != null) {
          _analysis = analysis;
          changed = true;
        }
        if (invitations != null) {
          _invitations = List<MatchInvitation>.of(invitations);
          changed = true;
        }
        _isLoadingAnalysis = false;
      });
    }
    if (update.kind == AppDataKind.aiRooms && rooms != null) {
      final ayueUnread = rooms.fold<int>(0, (total, room) {
        final kind = room['room_kind']?.toString();
        if (kind == 'match_hub' ||
            kind == 'legacy_proposal' ||
            room['is_proposal_room'] == true) {
          return total;
        }
        final raw = room['unread_count'];
        return total + (raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0);
      });
      final hubUnread = rooms
          .where((room) => room['room_kind']?.toString() == 'match_hub')
          .fold<int>(0, (total, room) {
            final raw = room['unread_count'];
            return total +
                (raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0);
          });
      setState(() {
        _ayueUnreadCount = ayueUnread;
        _hubUnreadCount = hubUnread;
      });
      changed = true;
    }
    if (changed) _rememberSnapshot();
  }

  void _restoreSnapshot() {
    final userId = AppSession.instance.userId;
    if (userId == null) return;
    final snapshot = MainTabSnapshotCache.instance.read<_MatchingPageSnapshot>(
      userId: userId,
      sessionEpoch: _sessionEpoch,
      slot: 'matching',
    );
    if (snapshot == null) return;
    _userId = userId;
    _analysis = snapshot.analysis;
    _invitations = List<MatchInvitation>.of(snapshot.invitations);
    _invitationDisplayNames = Map<String, String>.from(
      snapshot.invitationDisplayNames,
    );
    _ayueUnreadCount = snapshot.ayueUnreadCount;
    _hubPendingCount = snapshot.hubPendingCount;
    _hubUnreadCount = snapshot.hubUnreadCount;
    _hubSupported = snapshot.hubSupported;
    _pendingDates = List<AyuePendingDate>.of(snapshot.pendingDates);
    _isLoadingAnalysis = false;
    _isLoadingPendingDates = !snapshot.pendingDatesLoaded;
  }

  void _rememberSnapshot() {
    final userId = _userId;
    if (userId == null ||
        _isLoadingAnalysis ||
        AppSession.instance.epoch != _sessionEpoch) {
      return;
    }
    MainTabSnapshotCache.instance.write<_MatchingPageSnapshot>(
      userId: userId,
      sessionEpoch: _sessionEpoch,
      slot: 'matching',
      value: _MatchingPageSnapshot(
        analysis: _analysis,
        invitations: List<MatchInvitation>.of(_invitations),
        invitationDisplayNames: Map<String, String>.from(
          _invitationDisplayNames,
        ),
        ayueUnreadCount: _ayueUnreadCount,
        hubPendingCount: _hubPendingCount,
        hubUnreadCount: _hubUnreadCount,
        hubSupported: _hubSupported,
        pendingDates: List<AyuePendingDate>.of(_pendingDates),
        pendingDatesLoaded: !_isLoadingPendingDates,
      ),
    );
  }

  /// 切換雷達速度。長按開始時加速，放開時恢復常速。
  void _setRadarBoost(bool boosted) {
    if (_reduceMotion) return;
    final changing = _isRadarBoosted != boosted;
    _isRadarBoosted = boosted;
    if (changing) {
      // 以當前進度為基準無縫切換 duration，避免動畫跳幀。
      final value = _radarController.value;
      _radarController
        ..stop()
        ..duration = boosted ? _radarDurationBoost : _radarDurationNormal;
      _radarController.value = value;
      _radarController.repeat();
    }
    // 加速期間保持按壓樣貌，避免按鈕在加速瞬間彈回；解除加速由呼叫端放開。
    if (boosted && mounted) setState(() => _ayuePressed = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pendingDatesRefresh.setVisible(TickerMode.valuesOf(context).enabled);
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _pendingDatesRefresh.handleAppResumed();
    }
  }

  Future<void> _loadAnalysis({bool forceRefresh = false}) async {
    final user = await _authService.getCurrentUser();
    if (!mounted) return;
    if (user == null) {
      setState(() {
        _isLoadingAnalysis = false;
        _isLoadingPendingDates = false;
      });
      return;
    }
    _userId = user.$id;
    unawaited(_refreshHubSummary());
    try {
      final analysis = await AppDataCoordinator.instance.loadAnalysis(
        user.$id,
        fetch: () => _matchmakingService.getMatchingAnalysis(user.$id),
        forceRefresh: forceRefresh,
      );
      final invitations = await AppDataCoordinator.instance.loadNotifications(
        user.$id,
        fetch: () => _matchmakingService.getNotifications(user.$id),
      );
      final aiRooms = await AppDataCoordinator.instance
          .loadAiRooms(
            user.$id,
            fetch: () => _ayueV3Service.listAiRooms(user.$id),
          )
          .catchError((_) => <Map<String, dynamic>>[]);
      final ayueUnreadCount = aiRooms.fold<int>(0, (total, room) {
        final roomKind = room['room_kind']?.toString();
        if (roomKind == 'match_hub' ||
            roomKind == 'legacy_proposal' ||
            room['is_proposal_room'] == true) {
          return total;
        }
        final raw = room['unread_count'];
        final count = raw is num
            ? raw.toInt()
            : int.tryParse(raw?.toString() ?? '') ?? 0;
        return total + count;
      });
      final hubUnreadCount = aiRooms
          .where((room) => room['room_kind']?.toString() == 'match_hub')
          .fold<int>(0, (total, room) {
            final raw = room['unread_count'];
            final count = raw is num
                ? raw.toInt()
                : int.tryParse(raw?.toString() ?? '') ?? 0;
            return total + count;
          });
      final displayNames = <String, String>{};
      for (final invitation in invitations) {
        displayNames[invitation.fromUserId] = await _resolveDisplayName(
          invitation.fromUserId,
          invitation.fromUserName,
        );
      }
      if (!mounted) return;
      setState(() {
        _analysis = analysis;
        _invitations = invitations;
        _invitationDisplayNames = displayNames;
        _ayueUnreadCount = ayueUnreadCount;
        _hubUnreadCount = hubUnreadCount;
        _isLoadingAnalysis = false;
      });
      _rememberSnapshot();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingAnalysis = false);
      _showError(e.toString());
    }
    await _refreshPendingDates(markLoadingComplete: true);
  }

  Future<void> _refreshVisibleSections() async {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    await Future.wait([_refreshPendingDates(), _refreshHubSummary()]);
  }

  Future<void> _refreshHubSummary() async {
    final userId = _userId;
    if (userId == null || _hubSummaryInFlight) return;
    _hubSummaryInFlight = true;
    try {
      final status = await _ayueV3Service.getMatchStatus(userId);
      if (!mounted || AppSession.instance.epoch != _sessionEpoch) return;
      setState(() {
        _hubPendingCount = status.pendingActionCount;
        _hubSupported =
            status.matchHubV1Enabled ?? status.hubRoomId.trim().isNotEmpty;
      });
      _rememberSnapshot();
    } catch (_) {
      // A transport failure must not reset an existing invitation count.
    } finally {
      _hubSummaryInFlight = false;
    }
  }

  Future<void> _refreshPendingDates({bool markLoadingComplete = false}) async {
    final userId = _userId;
    if (userId == null || _pendingDatesRequestInFlight) {
      if (markLoadingComplete && mounted && _isLoadingPendingDates) {
        setState(() => _isLoadingPendingDates = false);
      }
      return;
    }
    _pendingDatesRequestInFlight = true;
    try {
      final dates = await _ayueV3Service.getPendingDates(userId: userId);
      if (!mounted) return;
      final changed = !pendingDateListsEqual(_pendingDates, dates);
      if (changed || _isLoadingPendingDates) {
        setState(() {
          _pendingDates = dates;
          _isLoadingPendingDates = false;
        });
        _rememberSnapshot();
      }
    } catch (e) {
      debugPrint('Failed to refresh pending dates: $e');
      if (mounted && markLoadingComplete && _isLoadingPendingDates) {
        setState(() => _isLoadingPendingDates = false);
      }
    } finally {
      _pendingDatesRequestInFlight = false;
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
    if (mounted) unawaited(_loadAnalysis(forceRefresh: true));
  }

  /// 恢復上次一般阿月對話；舊版留下的牽線／提案房記錄回到預設對話。
  /// 房間不存在時由目的頁降級，斷網時仍可閱讀一般房間快取。
  bool _openingAiChat = false;
  Future<void> _openAiChat() async {
    if (_openingAiChat) return;
    _openingAiChat = true;
    try {
      final userId = AppSession.instance.userId;
      final prefs = await _preferencesFuture;
      final lastRoomId = userId == null
          ? null
          : prefs.getString('last_ai_room_$userId');
      if (!mounted) return;
      await _openPage(
        MatchChatPage(
          aiRoomId:
              lastRoomId == null ||
                  lastRoomId.isEmpty ||
                  lastRoomId.endsWith('::match_hub') ||
                  lastRoomId.contains('::proposal::')
              ? null
              : lastRoomId,
        ),
      );
    } finally {
      _openingAiChat = false;
    }
  }

  bool _openingMatchHub = false;
  Future<void> _openMatchHub() async {
    if (_openingMatchHub) return;
    final userId = AppSession.instance.userId ?? _userId;
    if (userId == null || userId.isEmpty) {
      _showError('登入狀態尚未恢復，請稍後再試。');
      return;
    }
    _openingMatchHub = true;
    try {
      await _openPage(MatchHubPage(userId: userId));
    } finally {
      _openingMatchHub = false;
    }
  }

  Route<T> _dreamRoute<T>(Widget page) {
    return AppPageRoute<T>(builder: (_) => page);
  }

  @override
  Widget build(BuildContext context) {
    final page = DreamyColors.isEtherealDrift(context)
        ? _buildDrift(context)
        : _buildClassic(context);
    final userId = AppSession.instance.userId ?? _userId;
    if (userId == null) return page;
    return AppVoiceSurface(
      ownerId: userId,
      scope: 'matching',
      ready: !_isLoadingAnalysis,
      actions: const <String>[
        'match.query',
        'match.ayue_query',
        'app.navigate',
      ],
      targets: const <AppVoiceTarget>[],
      screenContent: <String, dynamic>{
        'kind': 'matching_overview',
        'content_permission': 'match_read',
        'title': '配對',
        'item_count': _invitations.length,
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': '阿月牽線',
            'status': _hubPendingCount > 0
                ? '有 $_hubPendingCount 則待回覆'
                : '目前沒有待回覆邀請',
          },
          <String, dynamic>{
            'title': '最近約會訊息',
            'status': _pendingDates.isEmpty
                ? '目前沒有待處理項目'
                : '有 ${_pendingDates.length} 項待處理',
          },
        ],
      },
      child: page,
    );
  }

  Widget _buildClassic(BuildContext context) {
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
                '今晚想讓 阿月更懂哪一部分的你？',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 22),
              AppVoiceInteractionAnchor(
                anchorIds: const <String>['voice.matching.find_ayue'],
                child: _buildEntranceCard(
                  icon: Icons.auto_awesome,
                  title: '和阿月聊聊',
                  subtitle: '回到上次的一般對話',
                  badgeCount: _ayueUnreadCount,
                  onTap: _openAiChat,
                ),
              ),
              const SizedBox(height: 12),
              AppVoiceInteractionAnchor(
                anchorIds: const <String>['voice.matching.match_hub'],
                child: _buildEntranceCard(
                  icon: Icons.favorite_rounded,
                  title: '阿月牽線',
                  compact: true,
                  subtitle: !_hubSupported
                      ? '邀請專區暫時離線，點此重新連線'
                      : _hubPendingCount > 0
                      ? '待你回覆 $_hubPendingCount 張牽線'
                      : '近期、指定主題與活動牽線邀請都在這裡',
                  badgeCount: _hubPendingCount,
                  showUnreadDot: _hubUnreadCount > 0,
                  onTap: _openMatchHub,
                ),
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
  // 阿月圖，圓緣下方貼「找阿月」標籤，再以「找阿月配對」按鈕進入 阿月聊天。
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
      body: SizedBox.expand(
        child: DreamyBackground(
          child: SafeArea(
            bottom: false,
            child: ListView(
              key: const ValueKey('matching-page-scroll'),
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                kDriftContainerPaddingMobile,
                24,
                kDriftContainerPaddingMobile,
                108 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _buildAyueHero(
                  context,
                  tokens,
                  isDark,
                  tertiary,
                  radarSignal,
                  heroGap: 20,
                  titleGap: 8,
                ),
                const SizedBox(height: 28),
                _buildDriftEntryButtons(context),
                const SizedBox(height: 28),
                if (!_isLoadingAnalysis && _invitations.isNotEmpty) ...[
                  _buildDriftInvitations(),
                  const SizedBox(height: 24),
                ],
                _buildDriftRecentMessages(
                  scale: 1,
                  navBarClear: 0,
                  totalHeight: 0,
                ),
                if (!_isLoadingAnalysis &&
                    _analysis.optimizationItems.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _buildDriftOptimization(),
                ],
              ],
            ),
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
    Color radarSignal, {
    required double heroGap,
    required double titleGap,
  }) {
    return Column(
      children: [
        Text(
          '探索專屬於你的心動脈絡',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: DreamyColors.textPrimaryColor(context),
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w800,
            height: 1.3,
            letterSpacing: 0.4,
          ),
        ),
        SizedBox(height: titleGap),
        Text(
          '聊聊近況或指定主題，阿月整理可能聊得來的人與活動邀請。',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: AppFontSize.small,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
        SizedBox(height: heroGap),
        // 中央大圓盤：背景動態雷達 + 圓盤包阿月圖與「找阿月」標籤一體點擊。
        // 長按圓盤時雷達加速掃描；放開時若手指仍在按鈕上則進入配對聊天室，
        // 若滑出範圍則僅恢復動畫。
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
              // 圓盤 + 找阿月標籤一體：點擊進入配對聊天室、長按加速雷達。
              // 按壓縮放由本頁面直接管理，避免長按被 PressableScale 內部手勢解除。
              AppVoiceInteractionAnchor(
                anchorIds: const <String>['voice.matching.find_ayue'],
                child: Semantics(
                  button: true,
                  label: '和阿月聊聊',
                  hint: '開啟阿月聊天室，探索同頻對象；長按可加速雷達掃描',
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onAyuePointerDown,
                    onPointerUp: _onAyuePointerUp,
                    onPointerCancel: _onAyuePointerCancel,
                    child: GestureDetector(
                      key: const ValueKey('matching_radar_gesture'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _onAyueTapUp,
                      onTapCancel: _onAyueTapCancel,
                      onLongPressStart: _onAyueLongPressStart,
                      onLongPressEnd: _onAyueLongPressEnd,
                      onLongPressCancel: _onAyueLongPressCancel,
                      child: SizedBox(
                        width: 268,
                        height: 288,
                        child: Center(
                          child: AnimatedScale(
                            scale: _ayuePressed ? 0.92 : 1,
                            duration: const Duration(milliseconds: 150),
                            curve: Curves.easeOut,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // 圓盤本體（阿月圖）
                                Container(
                                  key: _ayueCircleKey,
                                  width: 176,
                                  height: 176,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      center: const Alignment(-0.36, -0.32),
                                      colors: isDark
                                          ? [
                                              const Color(0xFF3A4256),
                                              const Color(0xFF10141F),
                                            ]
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
                                if (_ayueUnreadCount > 0)
                                  Positioned(
                                    top: 2,
                                    right: 2,
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minWidth: 24,
                                        minHeight: 24,
                                      ),
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE53935),
                                        borderRadius: BorderRadius.circular(
                                          kDriftRadiusFull,
                                        ),
                                        border: Border.all(
                                          color: DreamyColors.surface(context),
                                          width: 2,
                                        ),
                                      ),
                                      child: Text(
                                        _ayueUnreadCount > 99
                                            ? '99+'
                                            : '$_ayueUnreadCount',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: AppFontSize.small,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                // 找阿月 標籤：貼在圓緣下方，與圓盤一體點擊，
                                // 文字放大並強化玻璃感。
                                Positioned(
                                  bottom: 4,
                                  child: Container(
                                    key: _ayueLabelKey,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 22,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        kDriftRadiusFull,
                                      ),
                                      color: tokens.surfaceContainerHighest
                                          .withValues(
                                            alpha: isDark ? 0.55 : 0.7,
                                          ),
                                      border: Border.all(
                                        color: tertiary.withValues(alpha: 0.35),
                                        width: 1,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: tertiary.withValues(
                                            alpha: 0.2,
                                          ),
                                          blurRadius: 14,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      '找 阿 月',
                                      style: TextStyle(
                                        color: DreamyColors.textPrimaryColor(
                                          context,
                                        ),
                                        fontSize: AppFontSize.medium,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 3,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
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

  Widget _buildDriftEntryButtons(BuildContext context) {
    return Column(
      key: const ValueKey('matching-entry-buttons'),
      children: [
        AppVoiceInteractionAnchor(
          anchorIds: const <String>['voice.matching.match_hub'],
          child: _buildEntranceCard(
            icon: Icons.auto_awesome,
            title: '阿月牽線',
            compact: true,
            subtitle: !_hubSupported
                ? '邀請專區暫時離線，點此重新連線'
                : _hubPendingCount > 0
                ? '待你回覆 $_hubPendingCount 張牽線'
                : '近期、指定主題與活動牽線邀請都在這裡',
            badgeCount: _hubPendingCount,
            showUnreadDot: _hubUnreadCount > 0,
            onTap: _openMatchHub,
          ),
        ),
      ],
    );
  }

  // 最近消息：尚未確認的約會訊息（pending_partner 待回覆 / active 待確認）。
  // 只顯示約會相關、需使用者動作的訊息；純聊天室不在此顯示。
  // Share the page's scrollable; the message section grows with its content.
  Widget _buildDriftRecentMessages({
    required double scale,
    required double navBarClear,
    required double totalHeight,
  }) {
    return Column(
      key: const ValueKey('matching-recent-messages'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '最近消息',
          style: TextStyle(
            color: DreamyColors.textSubColor(context),
            fontSize: AppFontSize.small,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: kDriftStackGapSm * scale),
        DriftCard(
          radius: kDriftRadiusLg,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: _isLoadingPendingDates
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: TypingIndicator(label: '正在讀取最近消息'),
                )
              : _pendingDates.isEmpty
              ? _buildRecentEmpty()
              : Column(
                  children: [
                    for (
                      var index = 0;
                      index < _pendingDates.length;
                      index++
                    ) ...[
                      if (index > 0) const Divider(height: 1),
                      _buildPendingDateCard(_pendingDates[index]),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildRecentEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_available_outlined,
              size: 32,
              color: DreamyColors.textSubColor(context).withValues(alpha: 0.5),
            ),
            const SizedBox(height: 8),
            Text(
              '還沒有新消息',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.medium,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingDateCard(AyuePendingDate date) {
    final tokens = OtterTokens.of(context);
    final isDark = tokens.isDark;
    final tertiary = DreamyColors.tertiary(context);
    final form = date.form;
    final activity = (form['activity']?.toString() ?? '').isNotEmpty
        ? form['activity'].toString()
        : (form['title']?.toString().isNotEmpty == true
              ? form['title'].toString()
              : '約會邀請');
    final dateText = form['date']?.toString() ?? '';
    final startTime = form['start_time']?.toString() ?? '';
    final endTime = form['end_time']?.toString() ?? '';
    final location = form['location']?.toString() ?? '';
    final isInvite = date.needsInviteResponse;
    final statusLabel = isInvite ? '等待回覆' : '待你確認';
    final statusColor = isInvite ? DreamyColors.brand(context) : tertiary;

    return InkWell(
      onTap: () => _openDateChat(date),
      borderRadius: BorderRadius.circular(kDriftRadiusDefault),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 左側日期徽章
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: isDark ? 0.22 : 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: statusColor.withValues(alpha: 0.45),
                  width: 1,
                ),
              ),
              child: Icon(
                isInvite
                    ? Icons.mark_email_unread_outlined
                    : Icons.event_outlined,
                color: statusColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            // 中間內容
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          activity,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: DreamyColors.textPrimaryColor(context),
                            fontSize: AppFontSize.medium,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(kDriftRadiusFull),
                        ),
                        child: Text(
                          statusLabel,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: AppFontSize.small,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '與 ${date.otherName} 的約會',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.small,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (dateText.isNotEmpty || location.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (dateText.isNotEmpty) ...[
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 13,
                            color: DreamyColors.textSubColor(
                              context,
                            ).withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '$dateText'
                              '${startTime.isNotEmpty ? '  $startTime' : ''}'
                              '${endTime.isNotEmpty ? '–$endTime' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: AppFontSize.small,
                              ),
                            ),
                          ),
                        ],
                        if (dateText.isNotEmpty && location.isNotEmpty)
                          const SizedBox(width: 10),
                        if (location.isNotEmpty) ...[
                          Icon(
                            Icons.place_outlined,
                            size: 13,
                            color: DreamyColors.textSubColor(
                              context,
                            ).withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: DreamyColors.textSubColor(context),
                                fontSize: AppFontSize.small,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              color: tertiary.withValues(alpha: isDark ? 0.7 : 0.6),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  /// 點擊約會訊息 → 進入與對方的聊天室（約會協調卡片所在位置）。
  Future<void> _openDateChat(AyuePendingDate date) async {
    final currentUserId = _userId;
    if (currentUserId == null) return;

    var otherName = date.otherName.trim().isNotEmpty
        ? date.otherName.trim()
        : date.otherId;
    String? photoId;
    try {
      final profile = await _authService.getUserProfile(date.otherId);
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
    await _openPage(
      ChatRoomPage(
        currentUserId: currentUserId,
        otherUserId: date.otherId,
        otherUserName: otherName,
        otherUserPhotoId: photoId,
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
            fontSize: AppFontSize.small,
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
                    fontSize: AppFontSize.medium,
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
                    fontSize: AppFontSize.medium,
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
        child: const Center(child: TypingIndicator(label: '阿月正在調整推薦')),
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
              fontSize: AppFontSize.large,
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
                fontSize: AppFontSize.medium,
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
    int badgeCount = 0,
    bool showUnreadDot = false,
    bool compact = false,
  }) {
    return GlassCard(
      radius: compact ? 24 : 28,
      padding: EdgeInsets.symmetric(
        horizontal: 18,
        vertical: compact ? 12 : 18,
      ),
      onTap: onTap,
      child: Row(
        children: [
          GlowAvatar(
            size: compact ? 46 : 58,
            fallbackIcon: icon,
            glowColor: DreamyColors.primary,
          ),
          SizedBox(width: compact ? 12 : 16),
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
          if (badgeCount > 0) ...[
            Container(
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFE53935),
                borderRadius: BorderRadius.circular(kDriftRadiusFull),
              ),
              child: Text(
                badgeCount > 99 ? '99+' : '$badgeCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: AppFontSize.small,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (showUnreadDot)
            Semantics(
              label: '有未讀牽線通知',
              child: Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Color(0xFFE53935),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          if (showUnreadDot) const SizedBox(width: 10),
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
      _rememberSnapshot();
      return response;
    } on AyueV3ApiException catch (error) {
      if (error.isStaleMatchDecision) {
        await _loadAnalysis(forceRefresh: true);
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
    if (mounted) await _loadAnalysis(forceRefresh: true);
  }

  Widget _buildOptimizationSection() {
    if (_isLoadingAnalysis) {
      return const GlassCard(
        child: Center(child: TypingIndicator(label: '阿月正在調整推薦')),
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
    _dataSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pendingDatesRefresh.dispose();
    _radarController.dispose();
    _matchmakingService.dispose();
    _ayueV3Service.dispose();
    super.dispose();
  }
}

@visibleForTesting
bool pendingDateListsEqual(
  List<AyuePendingDate> left,
  List<AyuePendingDate> right,
) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.coordinationId != b.coordinationId ||
        a.otherId != b.otherId ||
        a.otherName != b.otherName ||
        a.status != b.status ||
        a.revision != b.revision ||
        a.initiatorId != b.initiatorId ||
        a.inviteeId != b.inviteeId ||
        !mapEquals(a.form, b.form) ||
        !mapEquals(a.confirmations, b.confirmations)) {
      return false;
    }
  }
  return true;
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
