import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../navigation/app_page_route.dart';
import '../../pages/ayue_calendar_page.dart';
import '../../pages/ayue_memory_page.dart';
import '../../pages/blocked_users_page.dart';
import '../../pages/chat_room_page.dart';
import '../../pages/create_post_page.dart';
import '../../pages/main_page.dart';
import '../../pages/match_chat_page.dart';
import '../../pages/match_hub_page.dart';
import '../../pages/mediator_private_chat_page.dart';
import '../../pages/settings_page.dart';
import '../../pages/voice_assistant_settings_page.dart';
import '../../services/match_hub_cards.dart';
import '../../theme/app_theme.dart';
import '../../widgets/match_hub_invitation_card.dart';
import '../app_session.dart';
import '../auth_service.dart';
import '../ayue_v3_api_service.dart';
import '../chat_service.dart';
import '../voice_operational_status.dart';
import '../voice_message_attempts.dart';
import '../device_location_service.dart';
import '../calendar_creation_notice.dart';
import '../google_calendar_api_service.dart';
import '../google_calendar_connection_controller.dart';
import '../matchmaking_api_service.dart';
import '../push_notification_service.dart';
import 'app_voice_models.dart';
import 'voice_date_planner.dart';
import 'app_voice_ayue_result.dart';
import 'app_voice_capabilities.dart';
import 'app_voice_dates.dart';
import 'app_voice_interaction.dart';
import 'app_voice_navigation_observer.dart';
import 'app_voice_conversation_updates.dart';
import 'app_voice_preferences.dart';
import 'app_voice_scope.dart';
import 'app_voice_visible_choice_registry.dart';

const _googleCalendarReadOnlyMessage =
    'Google 日曆目前採只讀授權，只能查詢行程；阿月無法修改、新增或取消 Google 行程。這次沒有更動任何行程，請到 Google 日曆變更。';

class _PendingMatchHubDecision {
  const _PendingMatchHubDecision({
    required this.card,
    required this.action,
    required this.expiresAt,
  });

  final Map<String, dynamic> card;
  final String action;
  final DateTime expiresAt;
}

class _BlockedVoiceUser {
  const _BlockedVoiceUser({required this.id, required this.name});

  final String id;
  final String name;
}

class AppVoiceActionExecutor {
  final GlobalKey<NavigatorState> navigatorKey;
  final AuthService _auth;
  final MatchmakingApiService _matchmaking;
  final ChatService _chat;
  final VoiceStatusApi _statusApi;
  final AyueV3ApiService _ayueV3;
  final AppVoicePreferences _preferences;
  final AppVoiceInteractionController _interaction;
  final DateTime Function() _now;
  void Function(AyueMatchStatus status)? onMatchStatusChanged;
  late final AppVoiceDates _dates = AppVoiceDates(_ayueV3, now: _now);
  AyueChatChoice? _pendingPublicChoice;
  _PendingMatchHubDecision? _pendingMatchHubDecision;
  final Map<String, AyueChatChoice> _pendingPrivateChoices =
      <String, AyueChatChoice>{};
  Timer? _matchProgressTimer;
  int _matchProgressGeneration = 0;
  bool _matchProgressPollInFlight = false;
  Future<void>? _postPageOpening;
  Completer<void>? _postPageOpeningCompleter;
  String? _voiceMatchingRoomId;
  String? _voiceMatchingRoomOwnerId;
  Future<String?>? _voiceMatchingRoomEnsure;
  int _voiceMatchingRoomGeneration = 0;

  AppVoiceActionExecutor(
    this.navigatorKey, {
    AuthService? auth,
    MatchmakingApiService? matchmaking,
    ChatService? chat,
    VoiceStatusApi? statusApi,
    AyueV3ApiService? ayueV3,
    AppVoicePreferences? preferences,
    AppVoiceInteractionController? interaction,
    DateTime Function()? now,
    this.onMatchStatusChanged,
  }) : _auth = auth ?? AuthService(),
       _matchmaking = matchmaking ?? MatchmakingApiService(),
       _chat = chat ?? ChatService(),
       _statusApi = statusApi ?? VoiceStatusApi.instance,
       _ayueV3 = ayueV3 ?? AyueV3ApiService(),
       _preferences = preferences ?? AppVoicePreferences.instance,
       _interaction =
           interaction ??
           AppVoiceInteractionController(
             preferences: preferences ?? AppVoicePreferences.instance,
           ),
       _now = now ?? DateTime.now;

  void clearVoiceSessionState() {
    _interaction.cancelVisuals();
    _dates.clear();
    _pendingPublicChoice = null;
    _pendingMatchHubDecision = null;
    _pendingPrivateChoices.clear();
    _matchProgressGeneration++;
    _matchProgressTimer?.cancel();
    _matchProgressTimer = null;
    _matchProgressPollInFlight = false;
    _releasePostPageOpening();
    _voiceMatchingRoomId = null;
    _voiceMatchingRoomOwnerId = null;
    _voiceMatchingRoomEnsure = null;
    _voiceMatchingRoomGeneration++;
  }

  static const Set<String> _postIntents = <String>{
    'post.open_draft',
    'post.replace_caption',
    'post.append_caption',
    'post.select_recent_photos',
    'post.request_publish',
  };

  Future<void> _waitForPostPageOpening() async {
    final opening = _postPageOpening;
    if (opening != null) await opening;
  }

  void _beginPostPageOpening() {
    if (_postPageOpeningCompleter != null) return;
    final completer = Completer<void>();
    _postPageOpeningCompleter = completer;
    _postPageOpening = completer.future;
  }

  void _releasePostPageOpening() {
    final completer = _postPageOpeningCompleter;
    _postPageOpeningCompleter = null;
    _postPageOpening = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  Future<void> _waitForPostPageScope() async {
    for (var attempt = 0; attempt < 40; attempt++) {
      if (AppVoiceScopeRegistry.instance.context.scope == 'post') return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<AppVoicePageScope?> _waitForProfileEditScope() async {
    for (var attempt = 0; attempt < 40; attempt++) {
      final scope = AppVoiceScopeRegistry.instance.current;
      if (scope != null &&
          scope is! AppVoiceTargetScope &&
          scope.voiceContext.scope == 'profile') {
        return scope;
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return null;
  }

  void _startMatchProgressWatch(String userId) {
    if (onMatchStatusChanged == null) return;
    final normalizedUserId = userId.trim();
    if (normalizedUserId.isEmpty) return;
    _matchProgressGeneration++;
    final generation = _matchProgressGeneration;
    _matchProgressTimer?.cancel();

    Future<void> poll() async {
      if (generation != _matchProgressGeneration ||
          _matchProgressPollInFlight) {
        return;
      }
      _matchProgressPollInFlight = true;
      try {
        final status = await _ayueV3.getMatchStatus(normalizedUserId);
        if (generation != _matchProgressGeneration) return;
        onMatchStatusChanged?.call(status);
        final state = status.search.status.toLowerCase();
        if (!const <String>{'queued', 'running', 'searching'}.contains(state)) {
          _matchProgressTimer?.cancel();
          _matchProgressTimer = null;
        }
      } catch (_) {
        // The visible MatchHub page and the next explicit status question can
        // still retry. A transient progress read must not fail the search.
      } finally {
        if (generation == _matchProgressGeneration) {
          _matchProgressPollInFlight = false;
        }
      }
    }

    unawaited(poll());
    _matchProgressTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(poll()),
    );
  }

  void clearPendingMatchHubDecision() => _pendingMatchHubDecision = null;

  Future<void> cancelMatchSearchForVoice() async {
    final userId = await _currentUserId();
    if (userId == null) return;
    try {
      await _ayueV3.cancelMatchSearch(userId);
      final status = await _ayueV3.getMatchStatus(userId);
      onMatchStatusChanged?.call(status);
    } catch (_) {
      // The next explicit progress read remains the source of truth.
    } finally {
      _matchProgressGeneration++;
      _matchProgressTimer?.cancel();
      _matchProgressTimer = null;
      _matchProgressPollInFlight = false;
    }
  }

  /// A visible user tap may always open the permission screen itself. This
  /// does not grant a voice permission or execute the blocked capability.
  Future<AppVoiceActionResult> openVoicePermissionSettingsFromUserGesture() =>
      _navigate('voice_settings');

  Future<AppVoiceActionResult> execute(AppVoiceAction action) async {
    if (!action.confirmed) {
      return const AppVoiceActionResult.failure('操作尚未完成確認。');
    }
    await _preferences.load();
    if (action.intent == 'date.plan' &&
            !const [
              'places',
              'public_ayue',
              'calendar_read',
            ].every(_preferences.allows) ||
        action.intent == 'memory.disable' &&
            !_preferences.allows('memory_read')) {
      return const AppVoiceActionResult.failure(
        '這项功能所需的資料權限尚未開啟。',
        errorCode: 'permission_denied',
      );
    }
    final permission = _isDirectMatchingCommand(action)
        ? 'match_read'
        : _permissionForIntent(action.intent);
    if (permission != null && !_preferences.allows(permission)) {
      return const AppVoiceActionResult.failure(
        '這項功能沒有授權，請到「阿月語音助理」設定開啟。',
        errorCode: 'permission_denied',
      );
    }
    for (final domainPermission in _domainPermissions(action)) {
      if (!_preferences.allows(domainPermission)) {
        return const AppVoiceActionResult.failure(
          '這項資料權限尚未開啟，請到「阿月語音助理」設定調整。',
          errorCode: 'permission_denied',
        );
      }
    }
    _interaction.resumeForAction();
    var pageScope = AppVoiceScopeRegistry.instance.current;
    if (_postIntents.contains(action.intent) &&
        pageScope?.voiceContext.scope != 'post') {
      // Gemini can emit the caption and photo operations in the same turn.
      // Let the first operation finish opening CreatePostPage, then route the
      // following operation into that page scope instead of pushing another
      // draft route.
      await _waitForPostPageOpening();
      pageScope = AppVoiceScopeRegistry.instance.current;
    }
    final ref = action.arguments['target_ref']?.toString() ?? '';
    AppVoiceTarget? boundTarget;
    if (ref.isNotEmpty) {
      if (pageScope is! AppVoiceTargetScope ||
          action.scope != pageScope.voiceContext.scope ||
          action.baseRevision != pageScope.voiceContext.revision) {
        return const AppVoiceActionResult.failure(
          '畫面項目已更新，請重新選擇。',
          errorCode: 'stale_target',
        );
      }
      boundTarget = pageScope.resolveTarget(ref);
      if (boundTarget == null) {
        return const AppVoiceActionResult.failure(
          '項目已失效，請重新讀取目前畫面。',
          errorCode: 'stale_target',
        );
      }
      if (!_preferences.allows('screen_read') ||
          !_preferences.allows(boundTarget.permission) ||
          !(appVoiceTargetKinds[action.intent]?.contains(boundTarget.kind) ??
              false) ||
          !boundTarget.actions.contains(action.intent)) {
        return const AppVoiceActionResult.failure(
          '目前項目沒有開放這項操作。',
          errorCode: 'permission_denied',
        );
      }
    }
    final scriptedInteraction = _usesScriptedInteraction(action);
    if (action.intent == 'post.open' &&
        boundTarget != null &&
        _interaction.animationsEnabled) {
      if (!await _interaction.waitForAnchor(boundTarget.ref) ||
          !_targetStillCurrent(boundTarget)) {
        return const AppVoiceActionResult.failure('這篇貼文尚未顯示在可操作區域，請稍後再試。');
      }
      await _interaction.animateTap(anchorIds: [boundTarget.ref]);
      if (!_targetStillCurrent(boundTarget)) {
        return const AppVoiceActionResult.failure('貼文清單已更新，請重新選擇。');
      }
    } else if (!scriptedInteraction &&
        appVoiceActionRisks[action.intent] != 'read') {
      await _interaction.animateAction(action, target: boundTarget);
      await _previewVisibleText(action, target: boundTarget);
    }
    if (action.intent == 'ui.target.select') {
      if (boundTarget == null || pageScope == null) {
        return const AppVoiceActionResult.failure(
          '請先指定目前畫面的項目。',
          errorCode: 'ambiguous_target',
        );
      }
      return pageScope.executeVoiceAction(action);
    }
    if (boundTarget?.kind == 'match_invitation') {
      if (action.intent == 'ayue.public_query' &&
          action.arguments['domain'] != 'matching') {
        return const AppVoiceActionResult.failure(
          '這個項目只支援牽線操作。',
          errorCode: 'unsupported',
        );
      }
      final choice = _delegatedChoiceAction(
        '${action.arguments['question'] ?? ''}',
      );
      if (choice != null &&
          _pendingMatchHubDecision != null &&
          _preferences.allows('match_actions')) {
        final owner = await _currentUserId();
        if (owner == null) {
          return const AppVoiceActionResult.failure(
            '請先登入。',
            errorCode: 'unauthenticated',
          );
        }
        return (await _tryDirectMatchingOperation(
          owner,
          '${action.arguments['question']}',
        ))!;
      }
      final decision = _hubDecisionAction(
        '${action.arguments['question'] ?? ''}',
      );
      if (decision == null || !_preferences.allows('match_actions')) {
        return const AppVoiceActionResult.failure(
          '請指定接受、婉拒或撤回，並開啟牽線操作權限。',
          errorCode: 'permission_denied',
        );
      }
      final owner = await _currentUserId();
      if (owner == null) {
        return const AppVoiceActionResult.failure(
          '請先登入。',
          errorCode: 'unauthenticated',
        );
      }
      return _prepareMatchHubDecision(
        owner,
        '${action.arguments['question'] ?? ''}',
        decision,
        boundTarget: boundTarget,
      );
    }
    if (pageScope != null && _scopeHandles(pageScope, action)) {
      // A navigation change is not evidence that an issued message failed.
      // Let the chat operation return its durable delivery outcome.
      if (action.intent == 'chat.request_send') {
        return pageScope.executeVoiceAction(action);
      }
      final exited = AppVoiceScopeRegistry.instance.waitUntilUnregistered(
        pageScope,
      );
      return Future.any<AppVoiceActionResult>(<Future<AppVoiceActionResult>>[
        pageScope.executeVoiceAction(action),
        exited.then(
          (_) => const AppVoiceActionResult.failure('原本的畫面已關閉，請再說一次你要做的事。'),
        ),
      ]);
    }
    final visibleChoiceAction = _visibleChoiceAction(action);
    if (visibleChoiceAction != null) {
      final button = await AppVoiceVisibleChoiceRegistry.instance.activate(
        visibleChoiceAction,
      );
      if (button.status != AppVoiceVisibleChoiceStatus.none) {
        return button.activated
            ? AppVoiceActionResult.success(button.message)
            : AppVoiceActionResult.failure(button.message);
      }
    }
    try {
      return switch (action.intent) {
        'date.plan' => await _planDate(action.arguments),
        'memory.disable' => await _disableMemory(
          action.arguments['label']?.toString() ?? '',
        ),
        'quota.query' => await readOperationalQuota(),
        'chat.status.query' => await readOperationalChatStatus(
          contactName: action.arguments['contact_name']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'app.digest.query' => await _readUnifiedDigest(),
        'app.search' => await _searchApp(
          action.arguments['query']?.toString() ?? '',
          <String>[
            for (final item
                in action.arguments['domains'] as List? ?? const <dynamic>[])
              item.toString(),
          ],
        ),
        'date.query' || 'date.respond' || 'date.update' || 'date.confirm' =>
          await _sharedDateAction(action, boundTarget: boundTarget),
        'app.navigate' => await _navigate(
          action.arguments['destination']?.toString() ?? '',
        ),
        'profile.open' => await _openProfile(const <String, dynamic>{}),
        'profile.patch' => await _openProfile(
          action.arguments['changes'] is Map
              ? Map<String, dynamic>.from(action.arguments['changes'] as Map)
              : const <String, dynamic>{},
        ),
        'settings.open' => await _openMainTab(3, '設定已開啟。'),
        'settings.set' => await _setSetting(action),
        'routine.save' => await _saveRoutine(action.arguments),
        'routine.run' => await _runRoutine(
          action.arguments['name']?.toString() ?? '',
        ),
        'routine.delete' => await _deleteRoutine(
          action.arguments['name']?.toString() ?? '',
        ),
        'post.open_draft' || 'post.replace_caption' || 'post.append_caption' =>
          await _openPostDraft(action.arguments['caption']?.toString() ?? ''),
        'profile.request_commit' => const AppVoiceActionResult.failure(
          '請先開啟個人資料編輯頁。',
        ),
        'post.request_publish' => const AppVoiceActionResult.failure(
          '請先開啟貼文草稿並選擇圖片。',
        ),
        'post.select_recent_photos' => await _openPostWithRecentPhotos(
          action.arguments['count'] is int
              ? action.arguments['count'] as int
              : (action.arguments['positions'] is List
                    ? (action.arguments['positions'] as List).length
                    : 3),
          positions: action.arguments['positions'] is List
              ? (action.arguments['positions'] as List).whereType<int>().toList(
                  growable: false,
                )
              : null,
        ),
        'calendar.query' => await _queryCalendar(
          action.arguments['range']?.toString() ?? 'upcoming',
          source: action.arguments['source']?.toString() ?? 'all',
          startDate: action.arguments['start_date']?.toString(),
          endDate: action.arguments['end_date']?.toString(),
        ),
        'calendar.create' => await _createCalendarEvent(action.arguments),
        'calendar.update' => await _updateCalendarEvent(
          action.arguments,
          boundTarget: boundTarget,
        ),
        'calendar.cancel' => await _cancelCalendarEvent(
          action.arguments,
          boundTarget: boundTarget,
        ),
        'personality.explore' => await _askPublicAyue(
          action.arguments['message']?.toString() ?? '',
          'profile',
        ),
        'match.query' => await _readDirectMatch(
          action.arguments['view']?.toString() ?? 'status',
        ),
        'match.ayue_query' => await _askMatchingAyue(
          action.arguments['question']?.toString() ?? '',
        ),
        'voice_script.matchmaker' => await _runVoiceScriptMatchmaker(
          action.arguments,
        ),
        'ayue.public_query' => await _askPublicAyue(
          action.arguments['question']?.toString() ?? '',
          action.arguments['domain']?.toString() ?? 'matching',
        ),
        'ayue.private_query' => await _askPrivateAyue(
          action.arguments['contact_name']?.toString() ?? '',
          action.arguments['question']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'ayue.private_open' => await _openPrivateAyue(
          action.arguments['contact_name']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'contacts.query' => await _listContacts(),
        'safety.blocked_users_query' => await _readBlockedUsers(),
        'safety.block_user' => await _blockUser(
          action.arguments['contact_name']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'safety.unblock_user' => await _unblockUser(
          action.arguments['contact_name']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'self.query' => await _readSelfProfile(
          action.arguments['detail']?.toString() ?? 'summary',
        ),
        'memory.query' => await _readMemories(
          action.arguments['query']?.toString() ?? '',
        ),
        'memory.add' => await _addMemory(action.arguments),
        'chat.open' => await _openChat(
          action.arguments['contact_name']?.toString() ?? '',
          boundTarget: boundTarget,
        ),
        'chat.request_send' => await _sendChatMessage(
          action,
          boundTarget: boundTarget,
        ),
        _ => const AppVoiceActionResult.failure('這項語音操作目前不支援。'),
      };
    } catch (error, stackTrace) {
      assert(() {
        debugPrint('App voice action failed: $error\n$stackTrace');
        return true;
      }());
      return AppVoiceActionResult.failure(
        '操作沒有完成，請稍後再試。',
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<void> _previewVisibleText(
    AppVoiceAction action, {
    AppVoiceTarget? target,
  }) async {
    String preview = '';
    if (action.intent == 'chat.request_send') {
      preview = action.arguments['message']?.toString() ?? '';
    } else if (action.intent == 'calendar.create' ||
        action.intent == 'calendar.update') {
      preview = <String>[
        for (final key in const <String>['title', 'location', 'notes'])
          if ('${action.arguments[key] ?? ''}'.trim().isNotEmpty)
            '${action.arguments[key]}'.trim(),
      ].join(' · ');
    } else if (action.intent == 'date.update') {
      final changes = action.arguments['changes'];
      if (changes is Map) {
        preview = <String>[
          for (final key in const <String>['activity', 'location', 'notes'])
            if ('${changes[key] ?? ''}'.trim().isNotEmpty)
              '${changes[key]}'.trim(),
        ].join(' · ');
      }
    }
    if (preview.trim().isEmpty) return;
    final anchorIds = <String>[
      if (target?.ref.trim().isNotEmpty == true) target!.ref,
      if (action.intent == 'chat.request_send' && target != null)
        'voice.chat.composer',
      if (action.intent.startsWith('calendar.')) 'voice.calendar.editor',
    ];
    if (action.intent == 'chat.request_send' &&
        target != null &&
        await _interaction.typeRegisteredText(
          anchorIds,
          preview,
          tapFirst: false,
        )) {
      return;
    }
    await _interaction.previewText(
      preview,
      anchorIds: anchorIds,
      tapFirst: false,
    );
  }

  bool _usesScriptedInteraction(AppVoiceAction action) {
    if (action.intent == 'app.navigate' ||
        action.intent == 'settings.open' ||
        action.intent == 'settings.set') {
      return true;
    }
    if (action.intent == 'profile.open' || action.intent == 'profile.patch') {
      return true;
    }
    if (_postIntents.contains(action.intent)) return true;
    if (action.intent.startsWith('safety.')) return true;
    if (action.intent == 'chat.open' ||
        action.intent == 'chat.request_send' ||
        action.intent == 'ayue.private_open' ||
        action.intent == 'ayue.private_query') {
      return true;
    }
    // The destination chat owns its composer tap and typing sequence.
    return action.intent == 'match.ayue_query' ||
        action.intent == 'personality.explore' ||
        action.intent == 'ayue.public_query' ||
        action.intent == 'voice_script.matchmaker';
  }

  bool _targetStillCurrent(AppVoiceTarget target) {
    final scope = AppVoiceScopeRegistry.instance.current;
    return scope is AppVoiceTargetScope &&
        scope.resolveTarget(target.ref) != null;
  }

  String _voiceErrorCode(Object error) {
    final detail = error.toString();
    if (detail.contains('agent_quota_exhausted') ||
        detail.contains('Agent 額度不足')) {
      return 'agent_quota_exhausted';
    }
    if (detail.contains('agent_quota_unavailable') ||
        detail.contains('暫時無法確認額度')) {
      return 'agent_quota_unavailable';
    }
    if (error is AyueV3ApiException && error.statusCode == 429) {
      return 'provider_rate_limited';
    }
    if (error is TimeoutException) return 'network_error';
    if (error is AyueV3ApiException) {
      return switch (error.statusCode) {
        401 => 'unauthenticated',
        403 => 'permission_denied',
        404 => 'not_found',
        409 => 'stale_target',
        400 || 422 => 'validation_failed',
        _ => 'network_error',
      };
    }
    return 'operation_failed';
  }

  String? _permissionForIntent(String intent) =>
      appVoiceActionPermissions[intent];

  List<String> _domainPermissions(AppVoiceAction action) {
    if (action.intent.startsWith('date.')) return const ['calendar_read'];
    final question = action.arguments['question']?.toString() ?? '';
    if (action.intent == 'calendar.update' ||
        action.intent == 'calendar.cancel') {
      return const <String>['calendar_read'];
    }
    if (action.intent == 'personality.explore') {
      return const <String>['memory_read'];
    }
    if (action.intent == 'match.ayue_query') {
      return <String>[
        if (RegExp(r'好玩|景點|景点|去處|去处|餐廳|餐厅|咖啡|地方').hasMatch(question) &&
            RegExp(
              r'一起去|一起玩|一起逛|陪我去|陪我玩|跟我去|和我去|同行|(?:和|跟|與|与)(?:誰|谁|哪位|哪個人|哪个人)(?:一起)?去',
            ).hasMatch(question) &&
            RegExp(
              r'和誰|跟誰|與誰|找誰|誰一起|誰陪我|誰跟我|誰和我|和谁|跟谁|与谁|找谁|哪位|哪個人|哪个人|(?:推薦|介紹|幫我找).*(?:人選|對象|朋友|旅伴|的人)',
            ).hasMatch(question))
          'places',
        if (_isMatchStartQuestion(question) ||
            <String>[
              '取消搜尋',
              '接受',
              '婉拒',
              '拒絕',
              '撤回',
              '同意',
              '願意',
              '有興趣',
              '先不用',
            ].any(question.contains) ||
            _isDelegatedConfirmation(question))
          'match_actions',
      ];
    }
    if (action.intent == 'ayue.private_query') {
      return <String>[
        'chat_content',
        if (<String>['通知對方', '傳給', '送出', '安排約會', '發起約會'].any(question.contains))
          'match_actions',
      ];
    }
    if (action.intent != 'ayue.public_query') return const <String>[];
    final domain = action.arguments['domain']?.toString();
    final permissions = <String>[
      if (domain == 'matching') 'match_read',
      if (domain == 'calendar') 'calendar_read',
      if (domain == 'web') 'web_search',
      if (domain == 'places') 'places',
      if (domain == 'memory' || domain == 'profile') 'memory_read',
    ];
    if (domain == 'calendar' &&
        (_isCalendarWriteQuestion(question) ||
            _isDelegatedConfirmation(question))) {
      permissions.add('calendar_write');
    }
    if (domain == 'matching' &&
        (_isMatchStartQuestion(question) ||
            <String>[
              '取消搜尋',
              '接受',
              '婉拒',
              '拒絕',
              '撤回',
              '同意',
              '願意',
              '有興趣',
              '先不用',
            ].any(question.contains) ||
            _isDelegatedConfirmation(question))) {
      permissions.add('match_actions');
    }
    return permissions;
  }

  bool _scopeHandles(AppVoicePageScope scope, AppVoiceAction action) {
    final name = scope.voiceContext.scope;
    if (action.intent == 'voice_script.matchmaker') {
      return const <String>['ayue_public', 'ayue_public_named'].contains(name);
    }
    if (action.intent == 'ui.choice.activate' &&
        const <String>{
          'ayue_public',
          'ayue_public_named',
          'ayue_private',
        }.contains(name)) {
      return true;
    }
    if (name == 'profile' &&
        (action.intent.startsWith('profile.') ||
            action.intent == 'post.open')) {
      return true;
    }
    if (name == 'public_profile' && action.intent == 'post.open') return true;
    if (name == 'chat' &&
        action.intent == 'chat.request_send' &&
        scope.voiceContext.featureStatus['surface_action_handler'] == true) {
      return true;
    }
    if (name == 'post' && action.intent.startsWith('post.')) return true;
    if (const <String>{'ayue_public', 'ayue_public_named'}.contains(name)) {
      if (!const <String>{
        'match.ayue_query',
        'ayue.public_query',
        'personality.explore',
      }.contains(action.intent)) {
        return false;
      }
      if (_visibleChoiceAction(action) != null &&
          AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice) {
        return true;
      }
      final activeVoiceRoomId = _voiceMatchingRoomId?.trim() ?? '';
      final exactVoiceRoom =
          scope is AppVoiceSessionRoomScope &&
          scope.isDedicatedVoiceSessionRoom &&
          activeVoiceRoomId.isNotEmpty &&
          scope.voiceSessionRoomId == activeVoiceRoomId;
      if (_isDirectMatchingCommand(action)) {
        final question = action.arguments['question']?.toString() ?? '';
        return exactVoiceRoom && _isMatchStartQuestion(question);
      }
      // Legacy and manually opened named rooms must not capture a fresh voice
      // session. The executor creates one dedicated room first; once that page
      // is active, later turns stay on its local streaming controller.
      return exactVoiceRoom;
    }
    if (name == 'ayue_private' && action.intent == 'ayue.private_query') {
      final currentName =
          scope.voiceContext.featureStatus['contact_name']?.toString() ?? '';
      final requestedName = action.arguments['contact_name']?.toString() ?? '';
      return requestedName.trim().isEmpty ||
          _normalizedContactName(currentName) ==
              _normalizedContactName(requestedName);
    }
    return false;
  }

  String _normalizedContactName(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？]'), '');

  Future<String?> _currentUserId() async {
    final cached = AppSession.instance.userId?.trim() ?? '';
    if (cached.isNotEmpty) return cached;
    try {
      final user = await _auth.getCurrentUser();
      final id = user?.$id.trim() ?? '';
      return id.isEmpty ? null : id;
    } catch (_) {
      return null;
    }
  }

  Future<NavigatorState?> _waitForNavigator() async {
    for (var attempt = 0; attempt < 40; attempt++) {
      final navigator = navigatorKey.currentState;
      if (navigator != null) return navigator;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  Future<void> _animateVisibleAnchor(String anchorId) async {
    if (!await _interaction.waitForAnchor(anchorId)) return;
    await _interaction.animateTap(anchorIds: <String>[anchorId]);
  }

  String? _visibleChoiceAction(AppVoiceAction action) {
    if (action.intent == 'ui.choice.activate') {
      final requested = action.arguments['action']?.toString() ?? '';
      return const <String>{'confirm', 'cancel'}.contains(requested)
          ? requested
          : null;
    }
    if (!const <String>{
      'match.ayue_query',
      'ayue.public_query',
      'ayue.private_query',
      'personality.explore',
    }.contains(action.intent)) {
      return null;
    }
    final phrase = action.intent == 'personality.explore'
        ? action.arguments['message']?.toString() ?? ''
        : action.arguments['question']?.toString() ?? '';
    return _delegatedChoiceAction(phrase);
  }

  Future<AppVoiceActionResult> _openMainTab(int index, String message) async {
    final navigator = await _waitForNavigator();
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法切換頁面。');
    }
    if (!await _returnToRootAnimated(navigator)) {
      return const AppVoiceActionResult.failure(
        '目前頁面有尚未完成的操作，請先完成或關閉後再切換。',
        errorCode: 'navigation_blocked',
      );
    }
    for (
      var attempt = 0;
      attempt < 40 && !MainPageController.instance.ready;
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!MainPageController.instance.ready) {
      return const AppVoiceActionResult.failure('主頁導覽尚未就緒，請稍後再試。');
    }
    final anchorId = switch (index) {
      0 => 'voice.nav.chat',
      1 => 'voice.nav.matching',
      2 => 'voice.nav.profile',
      3 => 'voice.nav.settings',
      _ => '',
    };
    if (anchorId.isNotEmpty) await _animateVisibleAnchor(anchorId);
    await MainPageController.instance.select(index);
    return AppVoiceActionResult.success(message);
  }

  Future<bool> _returnToRootAnimated(NavigatorState navigator) async {
    final safeTop = MediaQuery.maybeOf(navigator.context)?.padding.top ?? 24;
    for (var popCount = 0; popCount < 12 && navigator.canPop(); popCount++) {
      final route = AppVoiceNavigationObserver.instance.currentRouteFor(
        navigator,
      );
      if (route is PageRoute<dynamic> && _interaction.animationsEnabled) {
        await _interaction.animateTap(
          anchorIds: const <String>['voice.navigation.back'],
          fallback: Offset(28, safeTop + 28),
        );
      }
      final handled = await navigator.maybePop();
      if (!handled) return !navigator.canPop();
      await AppVoiceNavigationObserver.instance.waitForRemoval(route);
    }
    return !navigator.canPop();
  }

  Future<AppVoiceActionResult> _navigate(String destination) async {
    final mainTab = <String, int>{
      'chat': 0,
      'matching': 1,
      'profile': 2,
      'settings': 3,
    }[destination];
    if (mainTab != null) {
      return _openMainTab(mainTab, '已經幫你切換頁面。');
    }
    if (destination == 'profile_edit') {
      final tab = await _openMainTab(2, '');
      if (!tab.success) return tab;
      await _animateVisibleAnchor('voice.profile.edit');
      return _openProfile(const <String, dynamic>{}, parentReady: true);
    }
    switch (destination) {
      case 'voice_settings':
        final tab = await _openMainTab(3, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.settings.voice');
        return _pushAnimated(
          VoiceAssistantSettingsPage(
            proactiveCareEnabled:
                _preferences.runtimeFeatureStatus['proactive_care_enabled'] ??
                false,
          ),
          '阿月語音助理設定已開啟。',
        );
      case 'matching_ayue':
        final tab = await _openMainTab(1, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.matching.find_ayue');
        final matchingUserId = await _currentUserId();
        if (matchingUserId == null) {
          return const AppVoiceActionResult.failure('登入狀態尚未恢復，請稍後再試。');
        }
        final aiRoomId = await _ensureVoiceMatchingRoom(matchingUserId);
        if (aiRoomId == null) {
          return const AppVoiceActionResult.failure(
            '目前無法建立這次語音的配對阿月聊天室，請稍後再試。',
            errorCode: 'room_create_failed',
          );
        }
        return _pushAnimated(
          MatchChatPage(aiRoomId: aiRoomId, requireExactRoom: true),
          '配對阿月已開啟。',
        );
    }
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('登入狀態尚未恢復，請稍後再試。');
    }
    switch (destination) {
      case 'calendar':
        final tab = await _openMainTab(0, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.chat.calendar');
        return _pushAnimated(AyueCalendarPage(userId: userId), '阿月行事曆已開啟。');
      case 'match_hub':
        final tab = await _openMainTab(1, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.matching.match_hub');
        return _ensureMatchHubPage(userId, tabReady: true);
      case 'memory':
        final tab = await _openMainTab(2, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.profile.memory');
        return _pushAnimated(AyueMemoryPage(userId: userId), '阿月記住的事已開啟。');
      case 'blocked_users':
        final tab = await _openMainTab(3, '');
        if (!tab.success) return tab;
        return _pushAnimated(BlockedUsersPage(userId: userId), '封鎖名單已開啟。');
      case 'create_post':
        final tab = await _openMainTab(2, '');
        if (!tab.success) return tab;
        await _animateVisibleAnchor('voice.destination.create_post');
        final user = await _auth.getCurrentUser();
        if (user == null) {
          return const AppVoiceActionResult.failure('目前無法取得發文身分，請稍後再試。');
        }
        final profile = await _auth.getUserProfile(userId);
        _beginPostPageOpening();
        try {
          final result = await _pushAnimated(
            CreatePostPage(
              userId: userId,
              userName: profile.data['name']?.toString() ?? user.name,
              userPhotoId: profile.data['photo_id']?.toString(),
            ),
            '發文頁已開啟。',
          );
          await _waitForPostPageScope();
          return result;
        } finally {
          _releasePostPageOpening();
        }
      default:
        return const AppVoiceActionResult.failure('這個頁面目前不支援語音開啟。');
    }
  }

  Future<AppVoiceActionResult> _pushAnimated(
    Widget page,
    String message,
  ) async {
    final navigator = await _waitForNavigator();
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法開啟頁面。');
    }
    final route = AppPageRoute<void>(builder: (_) => page);
    unawaited(navigator.push<void>(route));
    await Future<void>.delayed(const Duration(milliseconds: 240));
    await WidgetsBinding.instance.endOfFrame;
    if (!route.isActive) {
      return const AppVoiceActionResult.failure('頁面開啟沒有完成，請再試一次。');
    }
    return AppVoiceActionResult.success(message);
  }

  Future<AppVoiceActionResult> _openProfile(
    Map<String, dynamic> patch, {
    bool parentReady = false,
  }) async {
    if (!parentReady) {
      final tab = await _openMainTab(2, '');
      if (!tab.success) return tab;
      await _animateVisibleAnchor('voice.profile.edit');
    }
    final user = await _auth.getCurrentUser();
    if (user == null) {
      return const AppVoiceActionResult.failure('需要先登入才能編輯個人資料。');
    }
    final profile = await _auth.getUserProfile(user.$id);
    final navigator = navigatorKey.currentState;
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法開啟個人資料。');
    }
    final animatePatch = patch.isNotEmpty && _interaction.animationsEnabled;
    unawaited(
      navigator.push<void>(
        AppPageRoute<void>(
          builder: (_) => ProfileEditPage(
            userData: profile.data,
            userId: user.$id,
            initialVoicePatch: animatePatch ? const <String, dynamic>{} : patch,
            onProfileUpdated: AppVoiceSettingsSync.instance.changed,
          ),
        ),
      ),
    );
    if (animatePatch) {
      final scope = await _waitForProfileEditScope();
      if (scope == null) {
        return const AppVoiceActionResult.failure('個人資料頁尚未準備完成，請再試一次。');
      }
      final context = scope.voiceContext;
      final applied = await scope.executeVoiceAction(
        AppVoiceAction(
          actionId: 'animated-profile-${DateTime.now().microsecondsSinceEpoch}',
          intent: 'profile.patch',
          arguments: <String, dynamic>{'changes': patch},
          scope: context.scope,
          baseRevision: context.revision,
          confirmed: true,
        ),
      );
      if (!applied.success) return applied;
    }
    return const AppVoiceActionResult.success('個人資料已開啟並填入語音草稿。');
  }

  Future<AppVoiceActionResult> _openPostDraft(String caption) async {
    if (caption.trim().isEmpty) {
      return const AppVoiceActionResult.failure('貼文草稿內容是空的。');
    }
    _beginPostPageOpening();
    try {
      final tab = await _openMainTab(2, '');
      if (!tab.success) return tab;
      await _animateVisibleAnchor('voice.destination.create_post');
      final user = await _auth.getCurrentUser();
      if (user == null) {
        return const AppVoiceActionResult.failure('需要先登入才能撰寫貼文。');
      }
      final profile = await _auth.getUserProfile(user.$id);
      final navigator = navigatorKey.currentState;
      if (navigator == null) {
        return const AppVoiceActionResult.failure('目前無法開啟貼文頁。');
      }
      final animateTyping = _interaction.animationsEnabled;
      unawaited(
        navigator
            .push<bool>(
              AppPageRoute<bool>(
                builder: (_) => CreatePostPage(
                  userId: user.$id,
                  userName: profile.data['name']?.toString() ?? user.name,
                  userPhotoId: profile.data['photo_id']?.toString(),
                  initialCaption: animateTyping ? null : caption,
                  skipDraftRestore: animateTyping,
                ),
              ),
            )
            .then((published) {
              if (published == true) AppVoiceSettingsSync.instance.changed();
            }),
      );
      await _waitForPostPageScope();
      if (animateTyping) {
        final scope = AppVoiceScopeRegistry.instance.current;
        final context = scope?.voiceContext;
        if (scope == null || context?.scope != 'post') {
          return const AppVoiceActionResult.failure('貼文頁尚未準備完成，請再試一次。');
        }
        final typed = await scope.executeVoiceAction(
          AppVoiceAction(
            actionId: 'animated-post-${DateTime.now().microsecondsSinceEpoch}',
            intent: 'post.open_draft',
            arguments: <String, dynamic>{'caption': caption},
            scope: context!.scope,
            baseRevision: context.revision,
            confirmed: true,
          ),
        );
        if (!typed.success) return typed;
      }
      return const AppVoiceActionResult.success('貼文草稿已開啟；可以手動選圖，或請我選相簿最近的照片。');
    } finally {
      _releasePostPageOpening();
    }
  }

  Future<AppVoiceActionResult> _askMatchingAyue(String question) {
    return _askPublicAyue(question, 'matching');
  }

  /// 「阿月語音腳本」的假配對演出：打開一般配對阿月聊天室後，
  /// 由聊天頁注入預先準備好的假訊息；全程不呼叫任何配對 API。
  Future<AppVoiceActionResult> _runVoiceScriptMatchmaker(
    Map<String, dynamic> arguments,
  ) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能與配對阿月互動。');
    }
    final query = arguments['question']?.toString() ?? '';
    final reason = arguments['reason']?.toString() ?? '';
    final tab = await _openMainTab(1, '');
    if (!tab.success) return tab;
    await _animateVisibleAnchor('voice.matching.find_ayue');
    final navigator = navigatorKey.currentState ?? await _waitForNavigator();
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月聊天室。');
    }
    final aiRoomId = await _ensureVoiceMatchingRoom(userId);
    if (aiRoomId == null) {
      return const AppVoiceActionResult.failure(
        '目前無法建立新的阿月聊天室，腳本的配對段落先跳過。',
        errorCode: 'room_create_failed',
      );
    }
    unawaited(
      navigator.push<void>(
        AppPageRoute<void>(
          builder: (_) =>
              MatchChatPage(aiRoomId: aiRoomId, requireExactRoom: true),
        ),
      ),
    );
    AppVoicePageScope? chatScope;
    for (var attempt = 0; attempt < 120; attempt++) {
      final current = AppVoiceScopeRegistry.instance.current;
      if (
          const <String>['ayue_public', 'ayue_public_named'].contains(
            current?.voiceContext.scope,
          )) {
        chatScope = current;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (chatScope == null) {
      return const AppVoiceActionResult.failure(
        '目前無法開啟阿月聊天室，腳本的配對段落先跳過。',
        errorCode: 'navigation_failed',
      );
    }
    return chatScope.executeVoiceAction(
      AppVoiceAction(
        actionId: 'script-matchmaker',
        intent: 'voice_script.matchmaker',
        arguments: <String, dynamic>{'question': query, 'reason': reason},
        confirmed: true,
      ),
    );
  }

  Future<AppVoiceActionResult> _readDirectMatch(String view) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能查看配對狀態。');
    }
    return switch (view) {
      'status' => _readMatchProgress(userId, '配對進度、結果與待確認邀請'),
      'hub' => _readMatchHub(userId),
      _ => const AppVoiceActionResult.failure('不支援這種配對資料查詢。'),
    };
  }

  bool _isDirectMatchingCommand(AppVoiceAction action) {
    if (action.intent == 'match.query') return true;
    if (action.intent != 'match.ayue_query' &&
        action.intent != 'ayue.public_query') {
      return false;
    }
    if (action.intent == 'ayue.public_query' &&
        action.arguments['domain']?.toString() != 'matching') {
      return false;
    }
    final question = action.arguments['question']?.toString().trim() ?? '';
    if (question.isEmpty) return false;
    if (_isMatchStartQuestion(question)) return true;
    if (_pendingMatchHubDecision != null &&
        _isDelegatedConfirmation(question)) {
      return true;
    }
    if (_isMatchProgressQuestion(question) || _mentionsMatchHub(question)) {
      return true;
    }
    return AppVoiceScopeRegistry.instance.context.scope == 'match_hub' &&
        (_hubDecisionAction(question) != null ||
            _isDelegatedConfirmation(question));
  }

  Future<AppVoiceActionResult?> _tryDirectMatchingOperation(
    String userId,
    String question,
  ) async {
    final pending = _pendingMatchHubDecision;
    final choiceAction = _delegatedChoiceAction(question);
    if (pending != null && choiceAction != null) {
      if (choiceAction == 'cancel') {
        _pendingMatchHubDecision = null;
        return const AppVoiceActionResult.success('好，這次牽線操作已取消。');
      }
      return _commitMatchHubDecision(userId, pending);
    }
    if (choiceAction != null &&
        AppVoiceScopeRegistry.instance.context.scope == 'match_hub') {
      return const AppVoiceActionResult.failure(
        '目前沒有等待確認的牽線操作，請先說要接受、婉拒或撤回哪一則。',
      );
    }
    if (_isMatchProgressQuestion(question)) {
      return _readMatchProgress(userId, question);
    }
    final decisionAction = _hubDecisionAction(question);
    if (decisionAction != null &&
        (_mentionsMatchHub(question) ||
            AppVoiceScopeRegistry.instance.context.scope == 'match_hub')) {
      return _prepareMatchHubDecision(userId, question, decisionAction);
    }
    if (_mentionsMatchHub(question)) {
      return _readMatchHub(userId);
    }
    return null;
  }

  bool _isMatchStartQuestion(String question) {
    final compact = question.toLowerCase().replaceAll(
      RegExp(r'[\s，,。.!！?？、]'),
      '',
    );
    if (RegExp(r'(?:不要|不用|不想)(?:再|幫我|替我)?(?:找|配對)').hasMatch(compact)) {
      return false;
    }
    if (const [
      '不要配對',
      '不想配對',
      '不要找',
      '不用找',
      '取消配對',
      "don'tfind",
      'donotfind',
      'stopmatching',
      'cancelmatching',
    ].any(compact.contains)) {
      return false;
    }
    if (const <String>{
      '新的配對',
      '新配對',
      '新的配對建議',
      '找個新配對',
      'newmatch',
      'newmatching',
    }.contains(compact)) {
      return true;
    }
    if (compact.contains('配對') &&
        const <String>['新的人', '新人', '新對象', '新配對'].any(compact.contains)) {
      return true;
    }
    return const <String>[
      '幫我找新的配對',
      '找新的配對',
      '找新配對',
      '尋找配對對象',
      '幫我找新對象',
      '找新對象',
      '開始配對',
      '開始找對象',
      '幫我找配對',
      '重新配對',
      '想找人一起',
      '找人一起',
      '找個人一起',
      '找對象一起',
      '想找旅伴',
      '找旅伴',
      'findnewmatch',
      'findanewmatch',
      'findmeanewmatch',
      'searchforanewmatch',
      'startnewmatch',
      'startanewmatch',
      'findnewpartner',
      'findmeanewpartner',
      'matchmewithsomeone',
      'startmatching',
      'findmatchingpartner',
    ].any(compact.contains);
  }

  bool _isMatchProgressQuestion(String question) {
    return <String>[
      '配對進度',
      '媒合進度',
      '搜尋進度',
      '配對狀態',
      '媒合狀態',
      '配對結果',
      '配對好了嗎',
      '媒合好了嗎',
      '配到誰',
      '配對到誰',
      '找到人了嗎',
      '找到對象了嗎',
      '有要確認',
      '待確認的配對',
      'match progress',
      'matching progress',
      'match status',
      'matching status',
      'match result',
      'matching result',
    ].any(question.toLowerCase().contains);
  }

  bool _mentionsMatchHub(String question) {
    return <String>[
      '阿月牽線',
      '牽線頁',
      '牽線邀請',
      '牽線卡',
      '邀請專區',
      '邀請內容',
      '有哪些邀請',
      'match hub',
      'introduction',
      'invitation',
    ].any(question.toLowerCase().contains);
  }

  String? _hubDecisionAction(String question) {
    final normalized = question.toLowerCase();
    if (<String>['撤回', '收回邀請', 'withdraw'].any(normalized.contains)) {
      return 'cancel';
    }
    if (<String>[
      '拒絕',
      '婉拒',
      '先不用',
      '這次不要',
      'decline',
      'reject',
    ].any(normalized.contains)) {
      return 'decline';
    }
    if (<String>[
      '接受',
      '同意',
      '願意認識',
      '有興趣',
      '認識看看',
      'accept',
    ].any(normalized.contains)) {
      return 'accept';
    }
    return null;
  }

  Future<AppVoiceActionResult> _readMatchProgress(
    String userId,
    String question,
  ) async {
    try {
      final status = await _ayueV3
          .getMatchStatus(userId)
          .timeout(const Duration(seconds: 12));
      onMatchStatusChanged?.call(status);
      if (const <String>{
        'queued',
        'running',
        'searching',
      }.contains(status.search.status.toLowerCase())) {
        _startMatchProgressWatch(userId);
      }
      final pendingCards = status.hubCards
          .where(canReplyToHubInvitation)
          .toList(growable: false);
      final pendingCount = status.pendingActionCount > pendingCards.length
          ? status.pendingActionCount
          : pendingCards.length;
      List<MatchContact> contacts = const <MatchContact>[];
      var contactsAvailable = true;
      final wantsContacts =
          _asksWhoMatched(question) &&
          pendingCount == 0 &&
          status.waitingOtherCount == 0;
      if (wantsContacts) {
        try {
          contacts = await _loadVoiceContacts(
            userId,
          ).timeout(const Duration(seconds: 3));
        } catch (_) {
          contactsAvailable = false;
        }
      }
      final canNavigate =
          navigatorKey.currentState != null ||
          (AppSession.instance.userId != null &&
              await _waitForNavigator() != null);
      AppVoiceActionResult? navigation;
      if (canNavigate) {
        navigation = await _ensureMatchHubPage(userId);
      }
      final search = status.search;
      final searchText = _describeMatchSearch(search);
      final contactText = !wantsContacts
          ? ''
          : !contactsAvailable
          ? '已接受的聊天室名單暫時讀取不到。'
          : contacts.isEmpty
          ? '目前沒有已接受、可以直接聊天的配對對象。'
          : '目前已配對並可以聊天的對象有：${contacts.take(5).map((contact) => contact.name).join('、')}。';
      final invitationText = pendingCount > 0
          ? '阿月牽線裡有 $pendingCount 則等你確認'
                '；${navigation?.success == true ? '可在目前頁面查看。' : '目前未能開啟牽線頁。'}'
          : status.waitingOtherCount > 0
          ? '另有 ${status.waitingOtherCount} 則正在等對方回覆。'
          : status.hubCards.isNotEmpty
          ? '阿月牽線目前有 ${status.hubCards.length} 則內容。'
          : '';
      final pageText = navigation?.success == true
          ? '我已開啟阿月牽線；上方是待你回覆、等待對方和已建立連結的數量，下方是目前邀請與歷史紀錄。'
          : '目前無法自動開啟阿月牽線，但已讀到最新配對狀態。';
      final readable = await _loadReadableHubCards(userId, status).timeout(
        const Duration(seconds: 3),
        onTimeout: () => (
          cards: mergeHubCards(status.hubCards, []),
          historyUnavailable: true,
        ),
      );
      final cardText = readable.cards.isEmpty
          ? '目前沒有待查看的牽線邀請。'
          : _describeHubCards(readable.cards);
      return AppVoiceActionResult.success(
        '$pageText $searchText $contactText'
        '${invitationText.isEmpty ? '' : ' $invitationText'} $cardText'
        '${readable.historyUnavailable ? ' 部分歷史邀請暫時無法讀取。' : ''}',
      );
    } on TimeoutException {
      return const AppVoiceActionResult.failure(
        '配對狀態讀取逾時，暫時無法確認最新結果；沒有重做配對或傳送邀請。',
        errorCode: 'network_error',
      );
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  bool _asksWhoMatched(String question) {
    return <String>[
      '配到誰',
      '配對到誰',
      '配對對象',
      '和誰配對',
      'who did i match',
      'my matches',
    ].any(question.toLowerCase().contains);
  }

  String _matchProgressStep(String step) {
    final normalized = step.toLowerCase();
    if (normalized.contains('rank') ||
        normalized.contains('score') ||
        normalized.contains('matchmaker')) {
      return '正在比較合適程度';
    }
    if (normalized.contains('candidate') ||
        normalized.contains('search') ||
        normalized.contains('vector')) {
      return '正在找候選對象';
    }
    if (normalized.contains('proposal') || normalized.contains('prepare')) {
      return '正在整理牽線結果';
    }
    if (normalized.contains('profile')) return '正在整理你的配對條件';
    return '';
  }

  String _describeMatchSearch(AyueMatchSearchState search) {
    final progress = search.progress.clamp(0, 100);
    final detail = _matchProgressStep(search.step);
    return switch (search.status.toLowerCase()) {
      'queued' => '目前已排入配對，正在等待開始。',
      'running' || 'searching' =>
        '目前正在配對，搜尋流程進度 $progress%${detail.isEmpty ? '。' : '，$detail。'}這是搜尋步驟進度，並非配對成功機率。',
      'completed' || 'complete' => '這一輪配對搜尋已完成。',
      'cancelled' || 'canceled' => '目前的配對搜尋已取消。',
      'failed' => '上一輪配對搜尋沒有完成，可以稍後再試。',
      'no_candidates' ||
      'insufficient_common_ground' => '這一輪沒有找到證據足夠的合適人選，可以調整活動或偏好後再試。',
      'quota_exceeded' => '今天的主動牽線次數已用完，之後可以再試；已收到的邀請仍可回覆。',
      'stale' => '上一輪搜尋條件已變更，請重新提出配對需求。',
      _ => '目前沒有進行中的配對搜尋。',
    };
  }

  Future<AppVoiceActionResult> _readMatchHub(String userId) async {
    try {
      final status = await _ayueV3
          .getMatchStatus(userId)
          .timeout(const Duration(seconds: 12));
      final navigation = await _ensureMatchHubPage(userId);
      if (!navigation.success) {
        final liveCards = status.hubCards;
        return AppVoiceActionResult.failure(
          liveCards.isEmpty
              ? navigation.message
              : '${_describeHubCards(liveCards)}；但${navigation.message}',
        );
      }
      // Let the visible page begin its own canonical refresh before optional
      // history hydration, which can require multiple state reads.
      final readable = await _loadReadableHubCards(userId, status).timeout(
        const Duration(seconds: 3),
        onTimeout: () => (
          cards: mergeHubCards(status.hubCards, []),
          historyUnavailable: true,
        ),
      );
      final cards = readable.cards;
      if (cards.isEmpty) {
        return AppVoiceActionResult.success(
          readable.historyUnavailable
              ? '阿月牽線已開啟；${_describeMatchSearch(status.search)}目前邀請歷史暫時無法讀取，請按頁面上的重新載入。'
              : '阿月牽線已開啟；${_describeMatchSearch(status.search)}目前沒有可查看的邀請。',
        );
      }
      final description = _describeHubCards(cards);
      return AppVoiceActionResult.success(
        '阿月牽線已開啟，${_describeMatchSearch(status.search)}$description'
        '${readable.historyUnavailable ? '；部分歷史邀請暫時無法讀取' : ''}',
      );
    } on TimeoutException {
      return const AppVoiceActionResult.failure(
        '牽線資料讀取逾時，可以稍後再查；目前沒有改動邀請。',
        errorCode: 'network_error',
      );
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<({List<Map<String, dynamic>> cards, bool historyUnavailable})>
  _loadReadableHubCards(String userId, AyueMatchStatus status) async {
    var cards = mergeHubCards(status.hubCards, <Map<String, dynamic>>[
      if (status.activeProposalCard != null) status.activeProposalCard!,
      if (status.relationshipProposal != null) status.relationshipProposal!,
      if (status.eventInvitation != null) status.eventInvitation!,
    ]);
    if (status.hubRoomId.trim().isEmpty) {
      return (
        cards: cards,
        historyUnavailable: status.matchHubV1Enabled == true,
      );
    }
    var historyUnavailable = false;
    try {
      final history = await _ayueV3.getAiRoomMessages(
        userId: userId,
        aiRoomId: status.hubRoomId,
        limit: 80,
      );
      final references = hubHistoryCards(history['messages']).take(20);
      final canonical = await Future.wait(
        references.map((reference) async {
          final id = hubMatchId(reference);
          if (id.isEmpty) return reference;
          try {
            final state = await _ayueV3.getMatchState(
              userId: userId,
              matchId: id,
            );
            return <String, dynamic>{...reference, ...state, 'match_id': id};
          } catch (_) {
            return <String, dynamic>{};
          }
        }),
      );
      cards = mergeHubCards(cards, canonical.where((card) => card.isNotEmpty));
    } catch (_) {
      // Live cards remain authoritative when optional history cannot load.
      historyUnavailable = true;
    }
    return (cards: cards, historyUnavailable: historyUnavailable);
  }

  Future<AppVoiceActionResult> _prepareMatchHubDecision(
    String userId,
    String question,
    String action, {
    AppVoiceTarget? boundTarget,
  }) async {
    try {
      final status = await _ayueV3.getMatchStatus(userId);
      final eligible = status.hubCards
          .where((card) {
            if (action == 'cancel') {
              return isCurrentHubInvitation(card) &&
                  card['stage']?.toString() == 'waiting_other';
            }
            return canReplyToHubInvitation(card);
          })
          .toList(growable: false);
      if (boundTarget != null && !_targetStillCurrent(boundTarget)) {
        return const AppVoiceActionResult.failure(
          '畫面項目已更新，請重新選擇。',
          errorCode: 'stale_target',
        );
      }
      final matches = boundTarget == null
          ? <Map<String, dynamic>>[]
          : eligible
                .where(
                  (card) =>
                      hubMatchId(card) == boundTarget.localId &&
                      hubRevision(card) == boundTarget.revision &&
                      AyueMatchProposalProjection.namespaceOf(card) ==
                          boundTarget.namespace,
                )
                .toList();
      if (boundTarget != null && matches.length != 1) {
        return const AppVoiceActionResult.failure(
          '邀請狀態已改變，請重新讀取並確認。',
          errorCode: 'stale_target',
        );
      }
      final resolved = boundTarget == null
          ? _resolveHubCard(eligible, question)
          : matches.single;
      if (resolved == null) {
        await _ensureMatchHubPage(userId);
        return AppVoiceActionResult.failure(
          eligible.isEmpty
              ? '目前沒有可以${_hubActionLabel(action)}的牽線邀請。'
              : '目前有多則邀請，請說「${_hubActionLabel(action)}第一個」或說出對方暱稱。',
        );
      }
      _pendingMatchHubDecision = _PendingMatchHubDecision(
        card: Map<String, dynamic>.from(resolved),
        action: action,
        expiresAt: _now().add(const Duration(seconds: 30)),
      );
      await _ensureMatchHubPage(userId);
      return AppVoiceActionResult.success(
        '要${_hubActionLabel(action)}「${_hubCardSubject(resolved)}」嗎？請說「確認」。',
        status: 'awaiting_confirmation',
      );
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    } catch (error) {
      return AppVoiceActionResult.failure(
        '目前無法讀取牽線邀請，請稍後再試。',
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Map<String, dynamic>? _resolveHubCard(
    List<Map<String, dynamic>> cards,
    String question,
  ) {
    if (cards.isEmpty) return null;
    final ordinal = _hubOrdinal(question);
    if (ordinal != null && ordinal > 0 && ordinal <= cards.length) {
      return cards[ordinal - 1];
    }
    final normalizedQuestion = _normalizedContactName(question);
    final named = cards
        .where((card) {
          final name = AyueMatchProposalProjection.nicknameOf(card);
          return name.isNotEmpty &&
              normalizedQuestion.contains(_normalizedContactName(name));
        })
        .toList(growable: false);
    if (named.length == 1) return named.single;
    return cards.length == 1 ? cards.single : null;
  }

  int? _hubOrdinal(String question) {
    final english = RegExp(
      r'\b(first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth)\b',
      caseSensitive: false,
    ).firstMatch(question)?.group(1)?.toLowerCase();
    final englishOrdinal = <String, int>{
      'first': 1,
      'second': 2,
      'third': 3,
      'fourth': 4,
      'fifth': 5,
      'sixth': 6,
      'seventh': 7,
      'eighth': 8,
      'ninth': 9,
      'tenth': 10,
    }[english];
    if (englishOrdinal != null) return englishOrdinal;
    final match = RegExp(
      r'第?\s*([一二兩三四五六七八九十]|\d{1,2})\s*(?:個|張|則|位)?',
    ).firstMatch(question);
    final value = match?.group(1);
    if (value == null) return null;
    return <String, int>{
          '一': 1,
          '二': 2,
          '兩': 2,
          '三': 3,
          '四': 4,
          '五': 5,
          '六': 6,
          '七': 7,
          '八': 8,
          '九': 9,
          '十': 10,
        }[value] ??
        int.tryParse(value);
  }

  Future<AppVoiceActionResult> _commitMatchHubDecision(
    String userId,
    _PendingMatchHubDecision pending,
  ) async {
    _pendingMatchHubDecision = null;
    if (_now().isAfter(pending.expiresAt)) {
      return const AppVoiceActionResult.failure('牽線確認已逾時，請重新提出操作。');
    }
    if (navigatorKey.currentState != null &&
        AppVoiceScopeRegistry.instance.context.scope != 'match_hub') {
      return const AppVoiceActionResult.failure('你已離開阿月牽線頁，請重新提出操作。');
    }
    final card = pending.card;
    final matchId = hubMatchId(card);
    if (matchId.isEmpty) {
      return const AppVoiceActionResult.failure('這張牽線邀請已失效。');
    }
    try {
      final result = await _ayueV3.decideMatch(
        userId: userId,
        matchId: matchId,
        action: pending.action,
        expectedStatus: hubStatus(card),
        expectedRevision: hubRevision(card),
        proposalNamespace: card['proposal_namespace']?.toString(),
        explicitReasons: const <String>[],
      );
      if (result.status != 'success') {
        AppVoiceConversationUpdates.instance.publishMatchHub(userId);
        return const AppVoiceActionResult.failure('邀請狀態已更新，請查看畫面上的最新結果。');
      }
      AppVoiceConversationUpdates.instance.publishMatchHub(userId);
      await _ensureMatchHubPage(userId);
      final reply = switch (pending.action) {
        'accept' when result.newStatus == 'accepted' => '雙方都已接受，牽線完成了。',
        'accept' => '已接受這則牽線，正在等待對方回覆。',
        'decline' => '已婉拒這則牽線。',
        'cancel' => '已撤回這則牽線。',
        _ => '牽線邀請已更新。',
      };
      return AppVoiceActionResult.success(reply);
    } on AyueV3ApiException catch (error) {
      AppVoiceConversationUpdates.instance.publishMatchHub(userId);
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _ensureMatchHubPage(
    String userId, {
    bool tabReady = false,
  }) async {
    if (navigatorKey.currentState == null &&
        AppSession.instance.userId == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月牽線頁。');
    }
    if (await _waitForNavigator() == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月牽線頁。');
    }
    if (AppVoiceScopeRegistry.instance.context.scope == 'match_hub') {
      AppVoiceConversationUpdates.instance.publishMatchHub(userId);
      return const AppVoiceActionResult.success('阿月牽線已開啟。');
    }
    if (!tabReady) {
      final tab = await _openMainTab(1, '');
      if (!tab.success) return tab;
    }
    final opened = await _pushAnimated(
      MatchHubPage(userId: userId),
      '阿月牽線已開啟。',
    );
    if (!opened.success) return opened;
    for (var attempt = 0; attempt < 20; attempt++) {
      if (AppVoiceScopeRegistry.instance.context.scope == 'match_hub') {
        AppVoiceConversationUpdates.instance.publishMatchHub(userId);
        return opened;
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return const AppVoiceActionResult.failure('阿月牽線頁沒有完成載入，請再試一次。');
  }

  String _hubActionLabel(String action) => switch (action) {
    'accept' => '接受',
    'decline' => '婉拒',
    'cancel' => '撤回',
    _ => '處理',
  };

  String _hubCardSubject(Map<String, dynamic> card) {
    final name = AyueMatchProposalProjection.nicknameOf(card);
    if (name.isNotEmpty) return name;
    final topic = hubInvitationTopic(card);
    if (topic.isNotEmpty) return topic;
    final event = AyueMatchProposalProjection.eventFrom(card);
    final eventTitle = event?['title']?.toString().trim() ?? '';
    return eventTitle.isNotEmpty ? eventTitle : '這則牽線';
  }

  String _describeHubCard(Map<String, dynamic> card) {
    card = publicHubCard(card);
    final subject = _hubCardSubject(card);
    final status = hubStatusLabel(card);
    final reason = matchHubInvitationReason(
      card,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    final shortened = reason.length > 120
        ? '${reason.substring(0, 120)}…'
        : reason;
    return shortened.isEmpty
        ? '$subject，$status'
        : '$subject，$status，$shortened';
  }

  String _describeHubCards(List<Map<String, dynamic>> cards) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final card in cards) {
      final group = switch (hubStatus(card)) {
        'draft' ||
        'pending' => canReplyToHubInvitation(card) ? '目前待你回覆' : '目前等待對方回覆',
        'accepted' => '歷史已接受',
        'declined' => card['decision_action'] == 'cancel' ? '歷史已撤回' : '歷史已拒絕',
        'cancelled' => '歷史已撤回',
        'expired' => '歷史已過期',
        'unavailable' => '歷史已失效',
        _ => '狀態不明，不能視為待確認',
      };
      (groups[group] ??= []).add(card);
    }
    return '共 ${cards.length} 則，包含目前與歷史紀錄。${groups.entries.map((group) => '${group.key} ${group.value.length} 則：${group.value.map(_describeHubCard).join('；')}').join('。')}';
  }

  Future<AppVoiceActionResult> _sharedDateAction(
    AppVoiceAction action, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能查看共同約會。');
    }
    final target = '${action.arguments['contact_name'] ?? ''}'.trim();
    if (action.intent == 'date.query' &&
        target.isEmpty &&
        boundTarget == null) {
      return _dates.list(userId);
    }
    final resolved = await _resolveContact(
      userId,
      target,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    if (action.intent == 'date.query') {
      return _dates.read(userId, contact.id, contact.name);
    }
    final result = await _dates.mutate(
      userId,
      contact.id,
      action.intent,
      action.arguments,
    );
    if (result.success) {
      AppSession.instance.calendarRevision.value++;
      if (navigatorKey.currentState != null) {
        // Shared form mutations are rendered by the original human chat card.
        await _openSentMessageChat(userId, contact);
      }
    }
    return result;
  }

  Future<AppVoiceActionResult> _askPublicAyue(
    String question,
    String domain, {
    String locationHint = '',
  }) async {
    if (!const <String>{
      'matching',
      'calendar',
      'web',
      'places',
      'memory',
      'profile',
    }.contains(domain)) {
      return const AppVoiceActionResult.failure('這個阿月查詢領域目前不支援。');
    }
    if (domain == 'calendar' &&
        !_isCalendarWriteQuestion(question) &&
        !_isDelegatedConfirmation(question)) {
      return _queryCalendar(_calendarRangeFromQuestion(question));
    }
    final prompt = question.trim();
    if (prompt.isEmpty) {
      return const AppVoiceActionResult.failure('配對問題是空的。');
    }
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能詢問配對阿月。');
    }
    String? voiceRoomId;
    Future<String?>? voiceRoomFuture;
    final directMatchingRequest =
        domain == 'matching' &&
        (_isMatchProgressQuestion(prompt) ||
            _mentionsMatchHub(prompt) ||
            (_pendingMatchHubDecision != null &&
                _delegatedChoiceAction(prompt) != null));
    final requiresVoiceRoom = domain != 'calendar' && !directMatchingRequest;
    if (domain == 'matching') {
      final direct = await _tryDirectMatchingOperation(userId, prompt);
      if (direct != null) return direct;
    }
    final choiceAction = _delegatedChoiceAction(prompt);
    final pendingChoice = _pendingPublicChoice;
    final useStructuredChoice =
        choiceAction != null &&
        pendingChoice != null &&
        !pendingChoice.isExpired;
    if (!useStructuredChoice && choiceAction == null) {
      _pendingPublicChoice = null;
    }
    final locationService = DeviceLocationService.instance;
    DeviceLocationSnapshot? deviceLocation;
    if (_preferences.allows('location_precise') &&
        locationService.state.enabled) {
      if (locationService.activeSnapshot == null) {
        await locationService.refreshIfEnabled();
      }
      deviceLocation = locationService.activeSnapshot;
    }
    if (domain == 'places' &&
        deviceLocation == null &&
        locationHint.trim().isEmpty) {
      final manualLocation = await _ayueV3.getProfileLocation(userId);
      if (manualLocation.displayName.trim().isEmpty &&
          manualLocation.city.trim().isEmpty) {
        return const AppVoiceActionResult.failure(
          '目前沒有開啟定位，也沒有手動所在地。請先告訴我城市和區域，'
          '例如「我在台中市西區」；我會開啟編輯個人資料填入，'
          '儲存後就能繼續查地點。',
        );
      }
    }
    if (requiresVoiceRoom) {
      // Conversational Public Ayue capabilities — including personality
      // exploration — share one newly created room for this voice session.
      // Validation above runs first so a rejected request creates no room.
      voiceRoomFuture = _ensureVoiceMatchingRoom(userId);
    }
    if (!useStructuredChoice) {
      final canNavigate =
          navigatorKey.currentState != null ||
          (AppSession.instance.userId != null &&
              await _waitForNavigator() != null);
      if (canNavigate) {
        // The room request already runs beside the visible tab transition, so
        // the exact UI sequence does not add a serial network delay.
        final tab = await _openMainTab(1, '');
        if (!tab.success) return tab;
        final aiRoomId = voiceRoomFuture == null ? null : await voiceRoomFuture;
        if (requiresVoiceRoom && aiRoomId == null) {
          return const AppVoiceActionResult.failure(
            '目前無法建立這次語音專用的阿月聊天室，請稍後再試。',
            errorCode: 'room_create_failed',
          );
        }
        return _openPublicAyueConversation(
          userId: userId,
          prompt: prompt,
          allowDeviceLocation: _preferences.allows('location_precise'),
          aiRoomId: aiRoomId,
          tabReady: true,
        );
      }
    }
    if (voiceRoomFuture != null) {
      voiceRoomId = await voiceRoomFuture;
      if (voiceRoomId == null) {
        return const AppVoiceActionResult.failure(
          '目前無法建立這次語音專用的阿月聊天室，請稍後再試。',
          errorCode: 'room_create_failed',
        );
      }
    }
    try {
      AyueV3FinalResponse? response;
      await for (final event in _ayueV3.streamPublicMessage(
        userId: userId,
        message: useStructuredChoice ? '' : prompt,
        choiceId: useStructuredChoice ? pendingChoice.id : null,
        choiceAction: useStructuredChoice ? choiceAction : null,
        deviceLocation: deviceLocation,
        aiRoomId: voiceRoomId,
      )) {
        if (event.type == 'run_started') {
          AppVoiceConversationUpdates.instance.publishPublic(userId);
        }
        if (event.type == 'final') {
          response = event.response;
          break;
        }
        if (event.type == 'error') {
          return AppVoiceActionResult.failure(
            event.reply?.trim().isNotEmpty == true
                ? event.reply!.trim()
                : '配對阿月暫時無法回覆。',
          );
        }
      }
      if (response == null) {
        return const AppVoiceActionResult.failure('配對阿月回覆中斷，請稍後再試。');
      }
      if (response.calendarStateChanged) {
        AppSession.instance.calendarRevision.value++;
      }
      final isVerifiedCalendarConfirmation =
          domain == 'calendar' &&
          useStructuredChoice &&
          choiceAction == 'confirm';
      if (isVerifiedCalendarConfirmation && !response.calendarStateChanged) {
        return const AppVoiceActionResult.failure('行事曆尚未真的變更，我沒有把它當成成功。');
      }
      _updatePublicChoice(response);
      AppVoiceConversationUpdates.instance.publishPublic(userId);
      return ayueVoiceResult(response);
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _openPublicAyueConversation({
    required String userId,
    required String prompt,
    required bool allowDeviceLocation,
    String? aiRoomId,
    bool tabReady = false,
  }) async {
    if (!tabReady) {
      final tab = await _openMainTab(1, '');
      if (!tab.success) return tab;
    }
    await _animateVisibleAnchor('voice.matching.find_ayue');
    final navigator = navigatorKey.currentState ?? await _waitForNavigator();
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月聊天室。');
    }
    final completed = Completer<AppVoiceActionResult>();
    void complete(AppVoiceActionResult result) {
      if (!completed.isCompleted) completed.complete(result);
    }

    unawaited(
      navigator
          .push<void>(
            AppPageRoute<void>(
              builder: (_) => MatchChatPage(
                aiRoomId: aiRoomId,
                requireExactRoom: aiRoomId?.trim().isNotEmpty == true,
                initialVoiceMessage: prompt,
                allowVoiceDeviceLocation: allowDeviceLocation,
                onInitialVoiceResponse: (response) {
                  _updatePublicChoice(response);
                  if (response.calendarStateChanged) {
                    unawaited(_openCalendarAfterChange(userId));
                  }
                  complete(_resultFromAyueResponse(response, '阿月這次沒有文字回覆。'));
                },
                onInitialVoiceError: (message) =>
                    complete(AppVoiceActionResult.failure(message)),
              ),
            ),
          )
          .then((_) {
            complete(const AppVoiceActionResult.failure('阿月聊天室已關閉。'));
          }),
    );
    return completed.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => const AppVoiceActionResult.failure('等待阿月回覆逾時。'),
    );
  }

  Future<String?> _ensureVoiceMatchingRoom(String userId) async {
    final existing = _voiceMatchingRoomId?.trim() ?? '';
    if (existing.isNotEmpty && _voiceMatchingRoomOwnerId == userId) {
      return existing;
    }
    if (_voiceMatchingRoomOwnerId != userId) _voiceMatchingRoomId = null;
    final pending = _voiceMatchingRoomEnsure;
    if (pending != null) return pending;
    final generation = _voiceMatchingRoomGeneration;
    final request = _createVoiceMatchingRoom(userId, generation);
    _voiceMatchingRoomEnsure = request;
    try {
      return await request;
    } finally {
      if (identical(_voiceMatchingRoomEnsure, request)) {
        _voiceMatchingRoomEnsure = null;
      }
    }
  }

  Future<String?> _createVoiceMatchingRoom(
    String userId,
    int generation,
  ) async {
    try {
      final result = await _ayueV3.createAiRoom(userId);
      final room = result['room'];
      final roomId = room is Map
          ? room['room_id']?.toString().trim() ?? ''
          : '';
      if (roomId.isEmpty || generation != _voiceMatchingRoomGeneration) {
        return null;
      }
      _voiceMatchingRoomId = roomId;
      _voiceMatchingRoomOwnerId = userId;
      return roomId;
    } on AyueV3ApiException {
      return null;
    }
  }

  AppVoiceActionResult _resultFromAyueResponse(
    AyueV3FinalResponse response,
    String emptyMessage,
  ) {
    return ayueVoiceResult(response, emptyMessage: emptyMessage);
  }

  Future<void> _openCalendarAfterChange(String userId) async {
    if (AppVoiceScopeRegistry.instance.context.scope == 'calendar') return;
    final navigator = await _waitForNavigator();
    if (navigator == null) return;
    await _navigate('calendar');
  }

  Future<AppVoiceActionResult> _queryCalendar(
    String requestedRange, {
    String source = 'all',
    String? startDate,
    String? endDate,
    String searchQuery = '',
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能查詢行事曆。');
    }
    final now = _now().toLocal();
    final requestedSource = source.trim().toLowerCase();
    if (!const <String>{
      'all',
      'personal',
      'google',
    }.contains(requestedSource)) {
      return const AppVoiceActionResult.failure('不支援這種行事曆來源。');
    }
    final sourceLabel = switch (requestedSource) {
      'personal' => 'App 個人行事曆',
      'google' => 'Google 日曆',
      _ => '所有行事曆',
    };
    final today = DateTime(now.year, now.month, now.day);
    final requestedStart = startDate?.trim() ?? '';
    final requestedEnd = endDate?.trim() ?? '';
    late final DateTime from;
    late final DateTime to;
    late final String rangeLabel;
    if (requestedStart.isNotEmpty || requestedEnd.isNotEmpty) {
      final parsedStart = _parseCalendarDate(requestedStart);
      final parsedEnd = _parseCalendarDate(requestedEnd);
      if (parsedStart == null ||
          parsedEnd == null ||
          parsedEnd.isBefore(parsedStart)) {
        return const AppVoiceActionResult.failure('行事曆查詢需要有效的起訖日期。');
      }
      from = parsedStart;
      to = parsedEnd.add(const Duration(days: 1));
      rangeLabel = requestedStart == requestedEnd
          ? '$requestedStart '
          : '$requestedStart 至 $requestedEnd ';
    } else {
      (from, to, rangeLabel) = _calendarRange(requestedRange, today);
    }
    try {
      final events = <AyueCalendarEvent>[];
      var internalReadable = false;
      var googleReadable = false;
      var googleWarning = '';
      final google = requestedSource == 'personal'
          ? null
          : GoogleCalendarConnectionController.instance;
      // Loading the App permission and Google connection is independent. Do
      // both before fetching events so a slow, disconnected Google account
      // cannot add a needless serial round trip to an App-calendar query.
      final gateResults = await Future.wait<dynamic>([
        requestedSource == 'google'
            ? Future<bool>.value(false)
            : _ayueV3.getMediatorCalendarAccess(userId),
        google?.ensureLoaded(userId) ?? Future<void>.value(),
      ]);
      final ayueAccess = gateResults.first == true;
      if (ayueAccess) {
        internalReadable = true;
      } else if (requestedSource == 'personal') {
        return const AppVoiceActionResult.failure(
          '阿月的 App 個人行事曆讀取權限尚未開啟，請到「行事曆設定」開啟。',
          errorCode: 'permission_denied',
        );
      }
      if (requestedSource == 'google' && !(google?.connected ?? false)) {
        return const AppVoiceActionResult.failure(
          'Google 日曆尚未連接，或授權已失效。',
          errorCode: 'not_ready',
        );
      }

      final internalEventsFuture = ayueAccess
          ? _ayueV3.getCalendarEvents(
              userId: userId,
              from: from,
              // The calendar API treats `to` as inclusive while this executor
              // uses an exclusive upper bound for filtering.
              to: to.subtract(const Duration(days: 1)),
            )
          : Future<List<AyueCalendarEvent>>.value(const <AyueCalendarEvent>[]);
      final googleEventsFuture = google?.connected == true
          ? () async {
              try {
                final fetched = <AyueCalendarEvent>[];
                final inclusiveEnd = to.subtract(const Duration(days: 1));
                var cursor = from;
                while (!cursor.isAfter(inclusiveEnd)) {
                  final candidateEnd = cursor.add(const Duration(days: 91));
                  final chunkEnd = candidateEnd.isAfter(inclusiveEnd)
                      ? inclusiveEnd
                      : candidateEnd;
                  fetched.addAll(
                    await google!.fetchEvents(
                      userId,
                      from: cursor,
                      to: chunkEnd,
                    ),
                  );
                  cursor = chunkEnd.add(const Duration(days: 1));
                }
                return fetched;
              } on GoogleCalendarApiException {
                if (requestedSource == 'google') rethrow;
                googleWarning = 'Google 日曆暫時無法讀取；';
                return const <AyueCalendarEvent>[];
              }
            }()
          : Future<List<AyueCalendarEvent>>.value(const <AyueCalendarEvent>[]);
      final fetchedEvents = await Future.wait<List<AyueCalendarEvent>>([
        internalEventsFuture,
        googleEventsFuture,
      ]);
      if (ayueAccess) {
        final internalEvents = fetchedEvents[0];
        events.addAll(
          requestedSource == 'personal'
              ? internalEvents.where((event) => event.sourceType == 'personal')
              : internalEvents,
        );
      }
      if (google?.connected == true) {
        events.addAll(fetchedEvents[1]);
        googleReadable = true;
      }
      if (requestedSource == 'all' && !internalReadable && !googleReadable) {
        return const AppVoiceActionResult.failure(
          '目前沒有可讀取的行事曆來源；請到「行事曆設定」開啟 App 行事曆讀取，或連接 Google 日曆。',
          errorCode: 'permission_denied',
        );
      }
      final uniqueEvents = <String, AyueCalendarEvent>{
        for (final event in events)
          '${event.sourceType}:${event.eventId}': event,
      }.values;
      final normalizedSearch = searchQuery.trim().toLowerCase();
      final visible =
          uniqueEvents.where((event) {
              final start = event.startAt?.toLocal();
              final searchable = <String>[
                event.title,
                event.location,
                event.notes,
                event.activity,
                ...event.participants,
              ].join(' ').toLowerCase();
              return event.status != 'cancelled' &&
                  start != null &&
                  !start.isBefore(from) &&
                  start.isBefore(to) &&
                  (normalizedSearch.isEmpty ||
                      searchable.contains(normalizedSearch));
            }).toList()
            ..sort((left, right) => left.startAt!.compareTo(right.startAt!));
      if (visible.isEmpty) {
        return AppVoiceActionResult.success(
          normalizedSearch.isEmpty
              ? '$googleWarning$sourceLabel的$rangeLabel沒有已安排的行程。'
              : '$googleWarning$sourceLabel的$rangeLabel沒有與「${_shortVoiceText(searchQuery, 40)}」吻合的行程。',
          data: {
            'events': <Map<String, dynamic>>[],
            'count': 0,
            'complete':
                googleWarning.isEmpty && (internalReadable || googleReadable),
          },
        );
      }
      const summaryLimit = 30;
      final summarized = visible.length <= summaryLimit
          ? visible
          : <AyueCalendarEvent>[
              for (var index = 0; index < summaryLimit; index++)
                visible[(index * (visible.length - 1) / (summaryLimit - 1))
                    .round()],
            ];
      final descriptions = summarized
          .map(
            (event) => _describeCalendarEvent(
              event,
              includeSource: requestedSource == 'all',
            ),
          )
          .toList();
      final remaining = visible.length - summarized.length;
      return AppVoiceActionResult.success(
        '$googleWarning$sourceLabel的$rangeLabel有 ${visible.length} 個行程：'
        '${descriptions.join('；')}'
        '${remaining > 0 ? '；中間另有 $remaining 個，可以打開行事曆查看' : ''}。',
        data: {
          'count': visible.length,
          'complete':
              googleWarning.isEmpty &&
              remaining == 0 &&
              (internalReadable || googleReadable),
          'events': [
            for (final e in summarized)
              {
                'title': e.title,
                'source_type': e.sourceType,
                'date': _calendarDate(e.startAt!.toLocal()),
                'start_time': _calendarClock(e.startAt!.toLocal()),
                'end_time': e.endAt == null
                    ? ''
                    : _calendarClock(e.endAt!.toLocal()),
                'end_date': e.endAt == null
                    ? ''
                    : _calendarDate(e.endAt!.toLocal()),
                'status': e.status,
              },
          ],
        },
      );
    } on GoogleCalendarApiException catch (error) {
      return AppVoiceActionResult.failure('Google 日曆目前無法讀取：$error');
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure('行事曆目前無法讀取：$error');
    }
  }

  Future<AppVoiceActionResult> _createCalendarEvent(
    Map<String, dynamic> arguments,
  ) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能新增行程。');
    }
    final title = arguments['title']?.toString().trim() ?? '';
    final date = arguments['date']?.toString().trim() ?? '';
    final startTime = arguments['start_time']?.toString().trim() ?? '';
    var endTime = arguments['end_time']?.toString().trim() ?? '';
    if (title.isEmpty || !_validCalendarDate(date) || !_validClock(startTime)) {
      return const AppVoiceActionResult.failure('新增行程需要有效的名稱、日期與開始時間。');
    }
    if (endTime.isEmpty) endTime = _defaultCalendarEnd(startTime);
    if (!_validClock(endTime) ||
        _clockMinutes(endTime)! <= _clockMinutes(startTime)!) {
      return const AppVoiceActionResult.failure('請補充晚於開始時間的結束時間。');
    }
    try {
      final location = await _resolveCalendarAddress(
        title,
        arguments['location']?.toString().trim() ?? '',
      );
      final created = await _ayueV3.createCalendarEvent(
        userId: userId,
        title: title,
        date: date,
        startTime: startTime,
        endTime: endTime,
        location: location,
        notes: arguments['notes']?.toString().trim() ?? '',
      );
      CalendarCreationNotice.instance.publish(userId, created);
      AppSession.instance.calendarRevision.value++;
      await _openCalendarAfterChange(userId);
      return AppVoiceActionResult.success(
        '已新增$title，時間是 $date $startTime 到 $endTime。${location.isEmpty ? '' : '地點：$location。'}',
      );
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<String> _resolveCalendarAddress(String title, String location) async {
    if (!_preferences.allows('places')) return location;
    final query = location.isEmpty || location.contains(title)
        ? (location.isEmpty ? title : location)
        : '$title $location';
    if (query.length < 3 ||
        const {
          '咖啡廳',
          '咖啡店',
          '餐廳',
          '吃飯',
          '喝咖啡',
          '開會',
          '上班',
          '打工',
          '體育館',
          '公園',
          '學校',
        }.contains(location.isEmpty ? title : location)) {
      return location;
    }
    // Existing street addresses are already more precise than a name search.
    if (RegExp(r'(路|街|巷|弄).{0,12}\d+號').hasMatch(location)) return location;
    String normalize(String value) => value
        .toLowerCase()
        .replaceAll(RegExp(r'[\s，,。·・—－-]'), '')
        .replaceAll('臺', '台');
    final token = 'voice-${DateTime.now().microsecondsSinceEpoch}';
    try {
      final suggestions = await _ayueV3
          .autocompletePlaces(input: query, sessionToken: token)
          .timeout(const Duration(seconds: 4));
      final matches = suggestions.where((item) {
        final name = normalize(item['name']?.toString() ?? '');
        final venue = normalize(title)
            .replaceAll(RegExp(r'^(?:去|到|拜訪|前往)'), '')
            .replaceAll(RegExp(r'(?:喝咖啡|吃飯|用餐)$'), '');
        return name.length >= 3 &&
            (normalize(query).contains(name) ||
                normalize(title).contains(name) ||
                (venue.length >= 3 && name.contains(venue)));
      }).toList();
      if (matches.length != 1) return location;
      final id = matches.single['place_id']?.toString() ?? '';
      if (id.isEmpty) return location;
      final place = await _ayueV3
          .getPlaceDetails(placeId: id, sessionToken: token)
          .timeout(const Duration(seconds: 4));
      final address = place?['address']?.toString().trim() ?? '';
      return address.isEmpty ? location : address;
    } catch (_) {
      // An unavailable/no-match Places lookup must not block saving the event.
      return location;
    }
  }

  Future<AppVoiceActionResult> _updateCalendarEvent(
    Map<String, dynamic> arguments, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能修改行程。');
    }
    final target = arguments['target']?.toString().trim() ?? '';
    if (_isGoogleCalendarTarget(target, boundTarget)) {
      return const AppVoiceActionResult.failure(
        _googleCalendarReadOnlyMessage,
        errorCode: 'unsupported',
      );
    }
    final resolved = await _resolveCalendarEvent(
      userId,
      target,
      boundTarget: boundTarget,
    );
    final event = resolved.$1;
    if (event == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    if (event.allDay || event.startAt == null || event.endAt == null) {
      return const AppVoiceActionResult.failure('全天行程目前仍需在行事曆頁面手動修改。');
    }

    final currentStart = event.startAt!.toLocal();
    final currentEnd = event.endAt!.toLocal();
    final date = arguments['date']?.toString().trim().isNotEmpty == true
        ? arguments['date'].toString().trim()
        : _calendarDate(currentStart);
    final requestedStart = arguments['start_time']?.toString().trim() ?? '';
    final requestedEnd = arguments['end_time']?.toString().trim() ?? '';
    var startTime = requestedStart.isEmpty
        ? _calendarClock(currentStart)
        : requestedStart;
    var endTime = requestedEnd.isEmpty
        ? _calendarClock(currentEnd)
        : requestedEnd;
    if (!_validCalendarDate(date) ||
        !_validClock(startTime) ||
        !_validClock(endTime)) {
      return const AppVoiceActionResult.failure('修改行程的日期或時間格式不正確。');
    }
    if (requestedStart.isNotEmpty && requestedEnd.isEmpty) {
      final duration = currentEnd.difference(currentStart).inMinutes;
      final endMinutes =
          _clockMinutes(startTime)! + (duration > 0 ? duration : 60);
      if (endMinutes >= 24 * 60) {
        return const AppVoiceActionResult.failure('新的時間會跨日，請明確說出結束時間。');
      }
      endTime = _clockFromMinutes(endMinutes);
    }
    if (_clockMinutes(endTime)! <= _clockMinutes(startTime)!) {
      return const AppVoiceActionResult.failure('結束時間必須晚於開始時間。');
    }
    final location = arguments.containsKey('location')
        ? arguments['location']?.toString().trim() ?? ''
        : event.location;
    final notes = arguments.containsKey('notes')
        ? arguments['notes']?.toString().trim() ?? ''
        : event.notes;
    final title = arguments.containsKey('title')
        ? arguments['title']?.toString().trim() ?? ''
        : event.title;
    if (title.isEmpty) {
      return const AppVoiceActionResult.failure('行程名稱不能是空白。');
    }
    try {
      await _ayueV3.updateCalendarEvent(
        userId: userId,
        event: event,
        changes: <String, dynamic>{
          if (arguments.containsKey('title')) 'title': title,
          'date': date,
          'start_time': startTime,
          'end_time': endTime,
          if (arguments.containsKey('location')) 'location': location,
          if (arguments.containsKey('notes')) 'notes': notes,
        },
      );
      AppSession.instance.calendarRevision.value++;
      await _openCalendarAfterChange(userId);
      return AppVoiceActionResult.success('已修改$title，並開啟行事曆。');
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _cancelCalendarEvent(
    Map<String, dynamic> arguments, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能取消行程。');
    }
    final target = arguments['target']?.toString().trim() ?? '';
    if (_isGoogleCalendarTarget(target, boundTarget)) {
      return const AppVoiceActionResult.failure(
        _googleCalendarReadOnlyMessage,
        errorCode: 'unsupported',
      );
    }
    final requestedDate = arguments['date']?.toString().trim() ?? '';
    final resolved = await _resolveCalendarEvent(
      userId,
      target,
      requestedDate: requestedDate,
      boundTarget: boundTarget,
    );
    final event = resolved.$1;
    if (event == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    try {
      await _ayueV3.cancelCalendarEvent(userId: userId, event: event);
      AppSession.instance.calendarRevision.value++;
      await _openCalendarAfterChange(userId);
      return AppVoiceActionResult.success('已取消${event.title}，並開啟行事曆。');
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<(AyueCalendarEvent?, String, String)> _resolveCalendarEvent(
    String userId,
    String target, {
    String? requestedDate,
    AppVoiceTarget? boundTarget,
  }) async {
    if (target.isEmpty && boundTarget == null) {
      return (null, '請說出要處理的行程名稱。', 'ambiguous_target');
    }
    final today = _now().toLocal();
    final requestedDateText = requestedDate?.trim() ?? '';
    final requestedDay = requestedDateText.isEmpty
        ? null
        : _parseCalendarDate(requestedDateText);
    if (requestedDateText.isNotEmpty && requestedDay == null) {
      return (null, '行程日期格式不正確。', 'validation_failed');
    }
    final todayDate = DateTime(today.year, today.month, today.day);
    final baseFrom = todayDate.subtract(const Duration(days: 30));
    final baseTo = todayDate.add(const Duration(days: 366));
    final from = requestedDay != null && requestedDay.isBefore(baseFrom)
        ? requestedDay.subtract(const Duration(days: 1))
        : baseFrom;
    final to = requestedDay != null && requestedDay.isAfter(baseTo)
        ? requestedDay.add(const Duration(days: 1))
        : baseTo;
    bool isOnRequestedDate(AyueCalendarEvent event) {
      if (requestedDay == null) return true;
      final start = event.startAt?.toLocal();
      return start != null &&
          DateTime(
            start.year,
            start.month,
            start.day,
          ).isAtSameMomentAs(requestedDay);
    }

    try {
      final events = await _ayueV3.getCalendarEvents(
        userId: userId,
        from: from,
        to: to,
      );
      final sharedMatches = events
          .where((event) {
            if (event.sourceType != 'date' || event.status == 'cancelled') {
              return false;
            }
            if (!isOnRequestedDate(event)) return false;
            if (boundTarget != null) {
              return event.eventId == boundTarget.localId;
            }
            final normalizedTarget = _normalizedCalendarLabel(target);
            final title = _normalizedCalendarLabel(event.title);
            return normalizedTarget.isNotEmpty &&
                (title == normalizedTarget ||
                    title.contains(normalizedTarget) ||
                    normalizedTarget.contains(title));
          })
          .toList(growable: false);
      if (sharedMatches.isNotEmpty) {
        return (null, '這是共同約會，請指定對象後使用共同約會修改流程。', 'unsupported');
      }
      final personalEvents = events
          .where((event) => event.sourceType == 'personal')
          .toList(growable: false);
      if (boundTarget != null) {
        if (!_targetStillCurrent(boundTarget)) {
          return (null, '畫面項目已更新，請重新選擇。', 'stale_target');
        }
        final matches = personalEvents
            .where((e) => e.eventId == boundTarget.localId)
            .toList();
        if (matches.length != 1 ||
            matches.single.revision != boundTarget.revision ||
            matches.single.status == 'cancelled') {
          return (null, '行程已更新或取消，請重新讀取並確認。', 'stale_target');
        }
        if (!isOnRequestedDate(matches.single)) {
          return (null, '目前選取的行程與指定日期不符，請重新選擇。', 'stale_target');
        }
        return (matches.single, '', '');
      }
      final normalizedTarget = _normalizedCalendarLabel(target);
      final available = personalEvents
          .where(
            (event) => event.status != 'cancelled' && isOnRequestedDate(event),
          )
          .toList(growable: false);
      final exact = available
          .where(
            (event) =>
                _normalizedCalendarLabel(event.title) == normalizedTarget,
          )
          .toList(growable: false);
      final candidates = exact.isNotEmpty
          ? exact
          : available
                .where((event) {
                  final title = _normalizedCalendarLabel(event.title);
                  return title.contains(normalizedTarget) ||
                      normalizedTarget.contains(title);
                })
                .toList(growable: false);
      if (candidates.length == 1) return (candidates.single, '', '');
      if (candidates.isEmpty) {
        return (
          null,
          '找不到可修改的 App 個人行程「$target」。Google 日曆目前只能查詢；若這是 Google 行程，請到 Google 日曆變更。',
          'not_found',
        );
      }
      return (null, '找到多個名稱符合「$target」的行程，請說得更完整一點。', 'ambiguous_target');
    } on AyueV3ApiException catch (error) {
      return (null, error.toString(), _voiceErrorCode(error));
    }
  }

  bool _isGoogleCalendarTarget(String target, AppVoiceTarget? boundTarget) {
    if (boundTarget?.attributes['source_type'] == 'google') return true;
    return RegExp(
      r'google\s*(?:日曆|行事曆|calendar)',
      caseSensitive: false,
    ).hasMatch(target);
  }

  String _normalizedCalendarLabel(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');

  bool _validCalendarDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    return DateTime.tryParse(value) != null;
  }

  int? _clockMinutes(String value) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  bool _validClock(String value) => _clockMinutes(value) != null;

  String _clockFromMinutes(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  String _defaultCalendarEnd(String startTime) {
    final start = _clockMinutes(startTime);
    if (start == null || start >= 23 * 60 + 59) return '';
    return _clockFromMinutes((start + 60).clamp(0, 23 * 60 + 59));
  }

  String _calendarDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  String _calendarClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  DateTime? _parseCalendarDate(String value) {
    if (!_validCalendarDate(value)) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || _calendarDate(parsed) != value) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  (DateTime, DateTime, String) _calendarRange(
    String requestedRange,
    DateTime today,
  ) {
    switch (requestedRange) {
      case 'today':
        return (today, today.add(const Duration(days: 1)), '今天');
      case 'tomorrow':
        final tomorrow = today.add(const Duration(days: 1));
        return (tomorrow, tomorrow.add(const Duration(days: 1)), '明天');
      case 'weekend':
        final daysUntilSaturday = (DateTime.saturday - today.weekday + 7) % 7;
        final saturday = today.add(Duration(days: daysUntilSaturday));
        return (saturday, saturday.add(const Duration(days: 2)), '這個週末');
      case 'next_week':
        var daysUntilMonday = (DateTime.monday - today.weekday + 7) % 7;
        if (daysUntilMonday == 0) daysUntilMonday = 7;
        final monday = today.add(Duration(days: daysUntilMonday));
        return (monday, monday.add(const Duration(days: 7)), '下週');
      case 'week':
        return (today, today.add(const Duration(days: 7)), '未來七天');
      default:
        return (today, today.add(const Duration(days: 30)), '未來一個月');
    }
  }

  String _calendarRangeFromQuestion(String question) {
    if (question.contains('明天')) return 'tomorrow';
    if (question.contains('今天')) return 'today';
    if (question.contains('週末') || question.contains('周末')) {
      return 'weekend';
    }
    if (question.contains('下週') || question.contains('下周')) {
      return 'next_week';
    }
    if (question.contains('這週') ||
        question.contains('这周') ||
        question.contains('七天')) {
      return 'week';
    }
    return 'upcoming';
  }

  bool _isCalendarWriteQuestion(String question) => <String>[
    '新增',
    '建立',
    '加入',
    '修改',
    '改到',
    '改成',
    '取消',
    '刪除',
  ].any(question.contains);

  bool _isDelegatedConfirmation(String question) {
    return _delegatedChoiceAction(question) != null;
  }

  String? _delegatedChoiceAction(String question) =>
      appVoiceVisibleChoiceAction(question);

  void _updatePublicChoice(AyueV3FinalResponse response) {
    final previous = _pendingPublicChoice;
    final resolution = response.choiceResolution;
    if (resolution != null && resolution.id == previous?.id) {
      _pendingPublicChoice = null;
    }
    final next = response.choicePrompt;
    if (next != null && !next.isExpired && !next.hubOnly) {
      _pendingPublicChoice = next;
    }
  }

  String _describeCalendarEvent(
    AyueCalendarEvent event, {
    bool includeSource = false,
  }) {
    final start = event.startAt!.toLocal();
    const weekdays = <String>['一', '二', '三', '四', '五', '六', '日'];
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    final date = '${start.month}/${start.day}週${weekdays[start.weekday - 1]}';
    final time = event.allDay
        ? '全天'
        : '${twoDigits(start.hour)}:${twoDigits(start.minute)}';
    final location = event.location.trim();
    final source = switch (event.sourceType) {
      'google' => 'Google 日曆',
      'date' => '共同約會',
      _ => 'App 個人',
    };
    return '${includeSource ? '[$source] ' : ''}$date $time ${event.title.trim()}'
        '${location.isEmpty ? '' : '，地點 $location'}';
  }

  Future<AppVoiceActionResult> _openPrivateAyue(
    String contactName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final current = AppVoiceScopeRegistry.instance.context;
    final currentContact =
        current.featureStatus['contact_name']?.toString() ?? '';
    if (current.scope == 'ayue_private' &&
        contactName.trim().isNotEmpty &&
        _normalizedContactName(currentContact) ==
            _normalizedContactName(contactName)) {
      return AppVoiceActionResult.success('$currentContact 的阿月悄悄話已經開啟。');
    }
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能開啟阿月悄悄話。');
    }
    final resolved = await _resolveContact(
      userId,
      contactName,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    if (navigatorKey.currentState == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月悄悄話。');
    }
    final chatReady = await _showContactChat(
      userId,
      contact,
      currentChatReady:
          boundTarget?.localId == contact.id && current.scope == 'chat',
    );
    if (!chatReady) {
      return const AppVoiceActionResult.failure('目前無法開啟指定的聊天室。');
    }
    await _animateVisibleAnchor('voice.chat.private_ayue');
    return _pushAnimated(
      MediatorPrivateChatPage(
        currentUserId: userId,
        otherUserId: contact.id,
        otherUserName: contact.name,
      ),
      '已開啟與 ${contact.name} 的阿月悄悄話。',
    );
  }

  Future<AppVoiceActionResult> _askPrivateAyue(
    String contactName,
    String question, {
    AppVoiceTarget? boundTarget,
  }) async {
    final prompt = question.trim();
    if (prompt.isEmpty) {
      return const AppVoiceActionResult.failure('悄悄話問題是空的。');
    }
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能使用阿月悄悄話。');
    }
    final resolved = await _resolveContact(
      userId,
      contactName,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    final canNavigate =
        navigatorKey.currentState != null ||
        (AppSession.instance.userId != null &&
            await _waitForNavigator() != null);
    if (canNavigate) {
      return _openPrivateAyueConversation(
        userId: userId,
        contact: contact,
        prompt: prompt,
        currentChatReady:
            boundTarget?.localId == contact.id &&
            AppVoiceScopeRegistry.instance.context.scope == 'chat',
      );
    }
    try {
      AyueV3FinalResponse? response;
      final choiceAction = _delegatedChoiceAction(prompt);
      final pendingChoice = _pendingPrivateChoices[contact.id];
      final useStructuredChoice =
          choiceAction != null &&
          pendingChoice != null &&
          !pendingChoice.isExpired;
      if (!useStructuredChoice && choiceAction == null) {
        _pendingPrivateChoices.remove(contact.id);
      }
      await for (final event in _ayueV3.streamPrivateMessage(
        userId: userId,
        otherId: contact.id,
        message: useStructuredChoice ? '' : prompt,
        choiceId: useStructuredChoice ? pendingChoice.id : null,
        choiceAction: useStructuredChoice ? choiceAction : null,
      )) {
        if (event.type == 'run_started') {
          AppVoiceConversationUpdates.instance.publishPrivate(
            userId,
            contact.id,
          );
        }
        if (event.type == 'final') {
          response = event.response;
          break;
        }
        if (event.type == 'error') {
          return AppVoiceActionResult.failure(
            event.reply?.trim().isNotEmpty == true
                ? event.reply!.trim()
                : '悄悄話暫時無法回覆。',
          );
        }
      }
      if (response == null) {
        return const AppVoiceActionResult.failure('悄悄話回覆中斷，請稍後再試。');
      }
      if (response.calendarStateChanged) {
        AppSession.instance.calendarRevision.value++;
      }
      final resolution = response.choiceResolution;
      if (resolution != null && resolution.id == pendingChoice?.id) {
        _pendingPrivateChoices.remove(contact.id);
      }
      final nextChoice = response.choicePrompt;
      if (nextChoice != null && !nextChoice.isExpired) {
        _pendingPrivateChoices[contact.id] = nextChoice;
      }
      AppVoiceConversationUpdates.instance.publishPrivate(userId, contact.id);
      final reply = response.messages
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .join('\n\n');
      final result = reply.isNotEmpty ? reply : response.reply.trim();
      return result.isEmpty
          ? const AppVoiceActionResult.failure('悄悄話這次沒有文字回覆。')
          : AppVoiceActionResult.success(result);
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _openPrivateAyueConversation({
    required String userId,
    required MatchContact contact,
    required String prompt,
    bool currentChatReady = false,
  }) async {
    if (!await _showContactChat(
      userId,
      contact,
      currentChatReady: currentChatReady,
    )) {
      return const AppVoiceActionResult.failure('目前無法開啟指定的聊天室。');
    }
    await _animateVisibleAnchor('voice.chat.private_ayue');
    final navigator = await _waitForNavigator();
    if (navigator == null) {
      return const AppVoiceActionResult.failure('目前無法開啟阿月悄悄話。');
    }
    final completed = Completer<AppVoiceActionResult>();
    void complete(AppVoiceActionResult result) {
      if (!completed.isCompleted) completed.complete(result);
    }

    unawaited(
      navigator
          .push<void>(
            AppPageRoute<void>(
              builder: (_) => MediatorPrivateChatPage(
                currentUserId: userId,
                otherUserId: contact.id,
                otherUserName: contact.name,
                initialVoiceMessage: prompt,
                onInitialVoiceResponse: (response) {
                  if (response.calendarStateChanged) {
                    unawaited(_openCalendarAfterChange(userId));
                  }
                  complete(_resultFromAyueResponse(response, '悄悄話這次沒有文字回覆。'));
                },
                onInitialVoiceError: (message) =>
                    complete(AppVoiceActionResult.failure(message)),
              ),
            ),
          )
          .then((_) {
            complete(const AppVoiceActionResult.failure('阿月悄悄話已關閉。'));
          }),
    );
    return completed.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => const AppVoiceActionResult.failure('等待悄悄話回覆逾時。'),
    );
  }

  Future<AppVoiceActionResult> _openChat(
    String contactName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能開啟聊天室。');
    }
    final resolved = await _resolveContact(
      userId,
      contactName,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    final opened = await _showContactChat(
      userId,
      contact,
      currentChatReady:
          boundTarget?.localId == contact.id &&
          AppVoiceScopeRegistry.instance.context.scope == 'chat',
    );
    return opened
        ? AppVoiceActionResult.success('${contact.name}的聊天室已開啟。')
        : const AppVoiceActionResult.failure('目前無法開啟指定的聊天室。');
  }

  Future<bool> _showContactChat(
    String userId,
    MatchContact contact, {
    bool currentChatReady = false,
  }) async {
    if (currentChatReady) return true;
    final tab = await _openMainTab(0, '');
    if (!tab.success) return false;
    await _animateVisibleAnchor('voice.chat.contact.${contact.id}');
    final opened = await _pushAnimated(
      ChatRoomPage(
        currentUserId: userId,
        otherUserId: contact.id,
        otherUserName: contact.name,
        mediatorUnreadCount: contact.mediatorUnreadCount,
      ),
      '',
    );
    return opened.success;
  }

  Future<AppVoiceActionResult> _listContacts([String searchQuery = '']) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能查看聊天對象。');
    }
    try {
      final allContacts = await _loadVoiceContacts(userId);
      final normalizedSearch = searchQuery.trim().toLowerCase();
      final contacts = normalizedSearch.isEmpty
          ? allContacts
          : allContacts
                .where(
                  (contact) =>
                      contact.name.toLowerCase().contains(normalizedSearch),
                )
                .toList(growable: false);
      if (contacts.isEmpty) {
        return AppVoiceActionResult.success(
          normalizedSearch.isEmpty
              ? '目前沒有已接受、可以直接聊天的配對對象。'
              : '聯絡人中沒有與「${_shortVoiceText(searchQuery, 30)}」吻合的對象。',
        );
      }
      final listed = contacts
          .take(8)
          .map((contact) => contact.name.trim())
          .join('、');
      final remaining = contacts.length > 8
          ? '，另外還有 ${contacts.length - 8} 位'
          : '';
      final unread = contacts
          .where((contact) => contact.unreadCount > 0)
          .take(3)
          .map((contact) => '${contact.name}有${contact.unreadCount}則未讀')
          .join('、');
      return AppVoiceActionResult.success(
        '目前可以聊天的配對對象有：$listed$remaining。'
        '${unread.isEmpty ? '' : '其中$unread。'}',
        data: {
          'count': contacts.length,
          'items': [
            for (final e in contacts.take(8))
              {'kind': 'contact', 'label': e.name},
          ],
        },
      );
    } on MatchmakingApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<List<_BlockedVoiceUser>> _loadBlockedVoiceUsers(String userId) async {
    final ids = await _chat.getBlockedUserIds(userId);
    return Future.wait(
      ids.map((id) async {
        try {
          final profile = await _auth
              .getUserProfile(id)
              .timeout(const Duration(seconds: 5));
          final name = profile.data['name']?.toString().trim() ?? '';
          return _BlockedVoiceUser(
            id: id,
            name: name.isEmpty ? '未命名使用者' : name,
          );
        } catch (_) {
          return _BlockedVoiceUser(id: id, name: '未命名使用者');
        }
      }),
    );
  }

  Future<(_BlockedVoiceUser?, String, String)> _resolveBlockedVoiceUser(
    String userId,
    String requestedName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final users = await _loadBlockedVoiceUsers(userId);
    if (boundTarget != null) {
      if (!_targetStillCurrent(boundTarget)) {
        return (null, '封鎖名單已更新，請重新選擇。', 'stale_target');
      }
      final matches = users
          .where((user) => user.id == boundTarget.localId)
          .toList();
      return matches.length == 1
          ? (matches.single, '', '')
          : (null, '這位使用者已不在封鎖名單中。', 'not_found');
    }
    if (users.isEmpty) return (null, '目前沒有已封鎖使用者。', 'not_found');
    final target = _normalizedContactName(requestedName);
    if (target.isEmpty && users.length == 1) return (users.single, '', '');
    final exact = users
        .where((user) => _normalizedContactName(user.name) == target)
        .toList();
    if (exact.length == 1) return (exact.single, '', '');
    final partial = users.where((user) {
      final name = _normalizedContactName(user.name);
      return target.isNotEmpty &&
          (name.contains(target) || target.contains(name));
    }).toList();
    if (partial.length == 1) return (partial.single, '', '');
    final candidates = (partial.isNotEmpty ? partial : users)
        .take(5)
        .map((user) => user.name)
        .join('、');
    return (null, '請說明要解除封鎖哪一位：$candidates。', 'ambiguous_target');
  }

  Future<AppVoiceActionResult> _readBlockedUsers() async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能查看封鎖名單。');
    }
    try {
      final users = await _loadBlockedVoiceUsers(userId);
      if (navigatorKey.currentState != null) {
        await _navigate('blocked_users');
      }
      if (users.isEmpty) {
        return const AppVoiceActionResult.success('目前沒有已封鎖使用者。');
      }
      final names = users.take(10).map((user) => user.name).join('、');
      return AppVoiceActionResult.success(
        '目前已封鎖 ${users.length} 位使用者：$names。',
        data: <String, dynamic>{
          'count': users.length,
          'items': [
            for (final user in users.take(10))
              <String, dynamic>{'kind': 'blocked_user', 'label': user.name},
          ],
        },
      );
    } catch (error) {
      return AppVoiceActionResult.failure(
        '目前無法讀取封鎖名單。',
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _blockUser(
    String contactName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能封鎖使用者。');
    }
    final resolved = await _resolveContact(
      userId,
      contactName,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    try {
      final result = await _chat.blockUser(
        blockerId: userId,
        blockedId: contact.id,
        source: 'app_voice',
      );
      if (navigatorKey.currentState != null) await _openMainTab(0, '');
      return AppVoiceActionResult.success(
        result.already ? '${contact.name}原本就在封鎖名單中。' : '已封鎖${contact.name}。',
      );
    } catch (error) {
      return AppVoiceActionResult.failure(
        '目前無法封鎖${contact.name}。',
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _unblockUser(
    String contactName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能解除封鎖。');
    }
    try {
      final resolved = await _resolveBlockedVoiceUser(
        userId,
        contactName,
        boundTarget: boundTarget,
      );
      final user = resolved.$1;
      if (user == null) {
        return AppVoiceActionResult.failure(
          resolved.$2,
          errorCode: resolved.$3,
        );
      }
      await _chat.unblockUser(blockerId: userId, blockedId: user.id);
      if (navigatorKey.currentState != null) await _navigate('blocked_users');
      return AppVoiceActionResult.success('已解除封鎖${user.name}。');
    } catch (error) {
      return AppVoiceActionResult.failure(
        '目前無法解除封鎖。',
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _readSelfProfile(String detail) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能讀取你的資料。');
    }
    final user = await _auth.getCurrentUser();
    if (user == null) {
      return const AppVoiceActionResult.failure('目前無法取得你的登入資料。');
    }
    Map<String, dynamic> data = const <String, dynamic>{};
    try {
      data = (await _auth.getUserProfile(userId)).data;
    } catch (_) {}
    final profileName = data['name']?.toString().trim() ?? '';
    final name = profileName.isNotEmpty ? profileName : user.name.trim();
    if (detail == 'name') {
      return AppVoiceActionResult.success(
        name.isEmpty ? '你的個人資料目前還沒有暱稱。' : '你是$name。',
      );
    }

    final facts = <String>[
      if (name.isNotEmpty) '你是$name',
      if (data['age'] != null) '${data['age']}歲',
      if (data['region']?.toString().trim().isNotEmpty == true)
        '來自${data['region'].toString().trim()}',
    ];
    final introduction = data['userinfo']?.toString().trim() ?? '';
    try {
      final analysis = await _matchmaking.getMatchingAnalysis(userId);
      final personality = analysis.deepProfileSummary.trim().isNotEmpty
          ? analysis.deepProfileSummary.trim()
          : analysis.personalitySummary.trim();
      if (personality.isNotEmpty &&
          !personality.contains('尚無') &&
          !personality.contains('未完成')) {
        facts.add('個性摘要是${_shortVoiceText(personality, 70)}');
      }
      if (analysis.currentContext.trim().isNotEmpty &&
          !analysis.currentContext.contains('尚無')) {
        facts.add('最近的狀態是${_shortVoiceText(analysis.currentContext, 50)}');
      }
    } catch (_) {
      // A profile-only answer is still valid while matching analysis is down.
    }
    if (introduction.isNotEmpty) {
      facts.add('自介提到${_shortVoiceText(introduction, 60)}');
    }
    if (facts.isEmpty) {
      return const AppVoiceActionResult.success('你的個人資料目前還很少，可以先到個人頁補充。');
    }
    return AppVoiceActionResult.success('${facts.join('；')}。');
  }

  Future<AppVoiceActionResult> _readMemories(String query) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能讀取阿月記憶。');
    }
    try {
      final allMemories = await _ayueV3.getProfileMemories(userId);
      var memories = allMemories;
      final compact = query.toLowerCase().replaceAll(
        RegExp(r'[\s，,。.!！?？]'),
        '',
      );
      final generic =
          compact.isEmpty ||
          RegExp(
            r'記憶|記住|記得|偏好|memory|memories|remember|preferences',
          ).hasMatch(compact);
      final normalizedQuery = generic ? '' : query.trim().toLowerCase();
      if (normalizedQuery.isNotEmpty) {
        memories = memories
            .where(
              (memory) =>
                  memory.label.toLowerCase().contains(normalizedQuery) ||
                  normalizedQuery.contains(memory.label.toLowerCase()),
            )
            .toList(growable: false);
      }
      if (memories.isEmpty) {
        if (allMemories.isNotEmpty) {
          return AppVoiceActionResult.success(
            '已讀取 ${allMemories.length} 則記憶，沒有與「${_shortVoiceText(query, 30)}」字面吻合的項目。現有主題包含：${allMemories.take(8).map((e) => e.label).join('、')}。請根據這些真實資料回答，不要說完全沒有記憶。',
          );
        }
        return AppVoiceActionResult.success(
          normalizedQuery.isEmpty
              ? '阿月目前還沒有記住你的長期偏好。'
              : '目前沒有找到和「${_shortVoiceText(query, 30)}」相關的阿月記憶。',
        );
      }
      final summary = memories
          .take(8)
          .map((memory) {
            final prefix = switch (memory.stance) {
              'dislike' => '不喜歡',
              'avoid' => '避免',
              'require' => '需要',
              _ => '喜歡',
            };
            return '$prefix${memory.label}';
          })
          .join('、');
      return AppVoiceActionResult.success('阿月記得你$summary。');
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  Future<AppVoiceActionResult> _planDate(Map<String, dynamic> arguments) async {
    final owner = await _currentUserId();
    if (owner == null) {
      return const AppVoiceActionResult.failure(
        '請先登入。',
        errorCode: 'unauthenticated',
      );
    }
    final epoch = AppSession.instance.epoch;
    final memoryAllowed = _preferences.allows('memory_read');
    final planner = VoiceDatePlanner(
      now: _now,
      isCurrent: () =>
          AppSession.instance.epoch == epoch &&
          const [
            'places',
            'public_ayue',
            'calendar_read',
          ].every(_preferences.allows) &&
          (!memoryAllowed || _preferences.allows('memory_read')),
      calendar: (values) => _queryCalendar(
        'upcoming',
        startDate: '${values['date']}',
        endDate: '${values['date']}',
      ),
      memories: () async => [
        for (final m in await _ayueV3.getProfileMemories(owner))
          {'label': m.label, 'stance': m.stance},
      ],
      places: (values) => _askPublicAyue(
        '請只搜尋並回傳可核對的地點卡片，不建立行程、不傳訊息、不訂位。'
            '城市／區域：${values['city']}。日期時間：${values['date']} ${values['start_time']}。'
            '${values['budget'] == null ? '' : '每人預算新台幣 ${values['budget']} 元。'}'
            '本次需求：${values['requirements'] ?? '適合約會'}。'
            '使用者授權採用的偏好：${jsonEncode(values['preferences'] ?? [])}。'
            '提供二至三個選項，缺少價格、交通或營業資料時明確註明待確認。',
        'places',
        locationHint: '${values['city']}',
      ),
    );
    return planner.run(owner, arguments, memoryAllowed: memoryAllowed);
  }

  Future<AppVoiceActionResult> _disableMemory(String label) async {
    final owner = await _currentUserId();
    if (owner == null) {
      return const AppVoiceActionResult.failure(
        '請先登入。',
        errorCode: 'unauthenticated',
      );
    }
    final epoch = AppSession.instance.epoch;
    final matches = (await _ayueV3.getProfileMemories(
      owner,
    )).where((memory) => memory.label.trim() == label.trim()).toList();
    if (AppSession.instance.epoch != epoch ||
        !_preferences.allows('memory_write') ||
        !_preferences.allows('memory_read')) {
      return const AppVoiceActionResult.failure(
        '帳號或權限已改變，沒有停用偏好。',
        errorCode: 'permission_denied',
      );
    }
    if (matches.length != 1) {
      return const AppVoiceActionResult.failure(
        '無法唯一確認這項偏好，請先查看記憶並指定完整名稱。',
        errorCode: 'ambiguous_target',
      );
    }
    await _ayueV3.disableProfileMemory(userId: owner, key: matches.single.key);
    // Discard comparisons based on a preference the user has just withdrawn.
    await VoiceDatePlanner.clear(owner);
    return AppVoiceActionResult.success('已停止使用長期偏好「$label」。');
  }

  Future<AppVoiceActionResult> _addMemory(
    Map<String, dynamic> arguments,
  ) async {
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能新增阿月記憶。');
    }
    final label = arguments['label']?.toString() ?? '';
    final stance = arguments['stance']?.toString() ?? '';
    final labelSchema =
        (appVoiceActionArgumentSchemas['memory.add']!['properties']
                as Map)['label']
            as Map;
    final limit = labelSchema['maxLength'] as int;
    if (label.trim().isEmpty || label.runes.length > limit) {
      return AppVoiceActionResult.failure(
        '記憶內容需要是一句 $limit 個 Unicode 字元以內的明確偏好，不會自動截短。',
      );
    }
    if (!const <String>{
      'like',
      'dislike',
      'require',
      'avoid',
    }.contains(stance)) {
      return const AppVoiceActionResult.failure('這種記憶類型目前不支援。');
    }
    try {
      final memory = await _ayueV3.addProfileMemory(
        userId: userId,
        label: label,
        stance: stance,
        requestId:
            'voice-${DateTime.now().microsecondsSinceEpoch}-${label.hashCode.abs()}',
      );
      if (navigatorKey.currentState != null) {
        await _navigate('memory');
      }
      final verb = switch (memory.stance) {
        'dislike' => '不喜歡',
        'avoid' => '想避免',
        'require' => '需要',
        _ => '喜歡',
      };
      return AppVoiceActionResult.success('我記住了：你$verb${memory.label}。');
    } on AyueV3ApiException catch (error) {
      return AppVoiceActionResult.failure(
        error.toString(),
        errorCode: _voiceErrorCode(error),
      );
    }
  }

  String _shortVoiceText(String value, int limit) {
    final compact = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return compact.length <= limit
        ? compact
        : '${compact.substring(0, limit)}…';
  }

  Future<List<MatchContact>> _loadVoiceContacts(String userId) async {
    final contacts = (await _matchmaking.getContacts(userId))
        .where(
          (contact) =>
              !contact.isLocked &&
              contact.id != 'ai_assistant' &&
              contact.name.trim().isNotEmpty,
        )
        .toList(growable: false);
    return Future.wait(
      contacts.map((contact) async {
        try {
          final profile = await _auth
              .getUserProfile(contact.id)
              .timeout(const Duration(seconds: 5));
          final profileName = profile.data['name']?.toString().trim() ?? '';
          if (profileName.isEmpty || profileName == contact.name) {
            return contact;
          }
          return MatchContact(
            id: contact.id,
            name: profileName,
            role: contact.role,
            context: contact.context,
            isLocked: contact.isLocked,
            mediatorUnreadCount: contact.mediatorUnreadCount,
            latestMessage: contact.latestMessage,
            unread: contact.unread,
            unreadCount: contact.unreadCount,
          );
        } catch (_) {
          return contact;
        }
      }),
    );
  }

  Future<AppVoiceActionResult> _sendChatMessage(
    AppVoiceAction action, {
    AppVoiceTarget? boundTarget,
  }) async {
    final contactName = action.arguments['contact_name']?.toString() ?? '';
    final message = action.arguments['message']?.toString() ?? '';
    final content = message.trim();
    if (content.isEmpty) {
      return const AppVoiceActionResult.failure('要傳送的訊息是空的。');
    }
    final userId = await _currentUserId();
    if (userId == null) {
      return const AppVoiceActionResult.failure('需要先登入才能傳送訊息。');
    }
    final resolved = await _resolveContact(
      userId,
      contactName,
      boundTarget: boundTarget,
    );
    final contact = resolved.$1;
    if (contact == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    var opened = false;
    final canNavigate = navigatorKey.currentState != null;
    if (canNavigate) {
      opened = await _showContactChat(
        userId,
        contact,
        currentChatReady:
            boundTarget?.localId == contact.id &&
            AppVoiceScopeRegistry.instance.context.scope == 'chat',
      );
      if (!opened) {
        return const AppVoiceActionResult.failure('目前無法開啟指定的聊天室，訊息沒有送出。');
      }
      final visibleScope = AppVoiceScopeRegistry.instance.current;
      if (visibleScope != null && visibleScope.voiceContext.scope == 'chat') {
        final context = visibleScope.voiceContext;
        final items = context.screen['items'] as List? ?? const <dynamic>[];
        final selectedRef = context.screen['selected_ref']?.toString() ?? '';
        final targetRef = selectedRef.isNotEmpty
            ? selectedRef
            : items
                  .whereType<Map>()
                  .map((item) => item['ref']?.toString() ?? '')
                  .firstWhere((ref) => ref.isNotEmpty, orElse: () => '');
        final visibleResult = await visibleScope.executeVoiceAction(
          AppVoiceAction(
            actionId: action.actionId,
            intent: action.intent,
            scope: context.scope,
            baseRevision: context.revision,
            confirmed: true,
            arguments: <String, dynamic>{
              'contact_name': contact.name,
              'message': content,
              if (targetRef.isNotEmpty) 'target_ref': targetRef,
            },
          ),
        );
        if (visibleResult.success ||
            !const <String>{
              'unsupported',
              'stale_target',
            }.contains(visibleResult.errorCode)) {
          return visibleResult;
        }
      }
    }
    final result = await _chat.sendVoiceMessage(
      senderId: userId,
      receiverId: contact.id,
      content: content,
    );
    final outcome = result.outcome;
    if (!outcome.sent) {
      return AppVoiceActionResult.failure(
        outcome.message,
        errorCode: outcome.errorCode,
        data: outcome.data,
      );
    }
    if (opened || boundTarget != null) {
      _interaction.clearRegisteredText(<String>[
        if (boundTarget?.ref.trim().isNotEmpty == true) boundTarget!.ref,
        'voice.chat.composer',
      ]);
    }
    final chatVisible = opened || await _openSentMessageChat(userId, contact);
    // Delivery is authoritative. A route transition failure after the Server
    // accepted the message must never be reported as a send failure, otherwise
    // a spoken retry can create a duplicate message.
    return AppVoiceActionResult.success(
      chatVisible
          ? '訊息已傳送給${contact.name}，聊天室已開啟。${outcome.senderMessage} ${outcome.cooldown.summary}'
          : '訊息已傳送給${contact.name}，但聊天室暫時無法開啟。${outcome.senderMessage} ${outcome.cooldown.summary}',
      data: outcome.data,
    );
  }

  Future<AppVoiceActionResult> readOperationalQuota() async {
    if (!_preferences.allows('status_read')) {
      return const AppVoiceActionResult.failure(
        '尚未開啟 App 狀態讀取權限。',
        errorCode: 'permission_denied',
      );
    }
    final owner = await _currentUserId();
    if (owner == null) {
      return const AppVoiceActionResult.failure(
        '請先登入。',
        errorCode: 'unauthenticated',
      );
    }
    final quota = await _statusApi.quota(owner);
    return AppVoiceActionResult(
      quota.known,
      quota.message,
      errorCode: quota.known ? null : 'agent_quota_unavailable',
      data: {'quota': quota.data},
    );
  }

  Future<AppVoiceActionResult> readOperationalChatStatus({
    String contactName = '',
    AppVoiceTarget? boundTarget,
  }) async {
    if (!_preferences.allows('chat_list')) {
      return const AppVoiceActionResult.failure(
        '尚未開啟聯絡人讀取權限。',
        errorCode: 'permission_denied',
      );
    }
    final owner = await _currentUserId();
    if (owner == null) {
      return const AppVoiceActionResult.failure(
        '請先登入。',
        errorCode: 'unauthenticated',
      );
    }
    final page = AppVoiceScopeRegistry.instance.context;
    if (contactName.isEmpty && boundTarget == null && page.scope != 'chat') {
      final contact = await VoiceMessageAttempts.instance.lastContact(owner);
      if (contact != null) {
        final result = await VoiceMessageAttempts.instance.readStatus(
          owner,
          contact,
          _statusApi,
        );
        return AppVoiceActionResult(
          result['success'] == true,
          result['message']?.toString() ?? '暫時無法查詢。',
          errorCode: result['error_code']?.toString(),
          data: {...statusMap(result['data']), 'local_contact_id': contact},
        );
      }
    }
    if (contactName.isEmpty && boundTarget == null && page.scope == 'chat') {
      contactName = page.featureStatus['contact_name']?.toString() ?? '';
      if (contactName.isEmpty) {
        final items = (page.screen['items'] as List? ?? [])
            .whereType<Map>()
            .where((e) => e['kind'] == 'contact')
            .toList();
        if (items.length == 1) {
          contactName = items.single['label']?.toString() ?? '';
        }
      }
    }
    final resolved = await _resolveContact(
      owner,
      contactName,
      boundTarget: boundTarget,
    );
    if (resolved.$1 == null) {
      return AppVoiceActionResult.failure(resolved.$2, errorCode: resolved.$3);
    }
    final contact = resolved.$1!;
    final result = await VoiceMessageAttempts.instance.readStatus(
      owner,
      contact.id,
      _statusApi,
    );
    final data = {...statusMap(result['data']), 'local_contact_id': contact.id};
    return AppVoiceActionResult(
      result['success'] == true,
      result['message']?.toString() ?? '暫時無法查詢。',
      errorCode: result['error_code']?.toString(),
      data: data,
    );
  }

  Future<bool> _openSentMessageChat(String userId, MatchContact contact) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final tab = await _openMainTab(0, '');
      if (tab.success) {
        final opened = await _pushAnimated(
          ChatRoomPage(
            currentUserId: userId,
            otherUserId: contact.id,
            otherUserName: contact.name,
            mediatorUnreadCount: contact.mediatorUnreadCount,
          ),
          '',
        );
        if (opened.success) return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    return false;
  }

  Future<(MatchContact?, String, String)> _resolveContact(
    String userId,
    String requestedName, {
    AppVoiceTarget? boundTarget,
  }) async {
    final contacts = await _loadVoiceContacts(userId);
    if (boundTarget != null) {
      if (!_targetStillCurrent(boundTarget)) {
        return (null, '畫面項目已更新，請重新選擇。', 'stale_target');
      }
      final matches = contacts
          .where((e) => e.id == boundTarget.localId)
          .toList();
      if (matches.length != 1) {
        return (null, '這位對象目前無法聊天，請重新讀取名單。', 'not_found');
      }
      return (matches.single, '', '');
    }
    if (contacts.isEmpty) return (null, '目前沒有已接受的配對對象。', 'not_found');
    String normalized(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？]'), '');
    final target = normalized(requestedName);
    if (target.isEmpty && contacts.length == 1) {
      return (contacts.single, '', '');
    }
    final exact = contacts
        .where((contact) => normalized(contact.name) == target)
        .toList(growable: false);
    if (exact.length == 1) return (exact.single, '', '');
    final partial = contacts
        .where((contact) {
          final name = normalized(contact.name);
          return target.isNotEmpty &&
              (name.contains(target) || target.contains(name));
        })
        .toList(growable: false);
    if (partial.length == 1) return (partial.single, '', '');
    final candidates = (partial.isNotEmpty ? partial : contacts)
        .take(3)
        .map((contact) => contact.name)
        .join('、');
    return (null, '請說明是哪一位：$candidates。', 'ambiguous_target');
  }

  Future<AppVoiceActionResult> _openPostWithRecentPhotos(
    int count, {
    List<int>? positions,
  }) async {
    _beginPostPageOpening();
    try {
      final tab = await _openMainTab(2, '');
      if (!tab.success) return tab;
      await _animateVisibleAnchor('voice.destination.create_post');
      final user = await _auth.getCurrentUser();
      if (user == null) {
        return const AppVoiceActionResult.failure('需要先登入才能選取貼文照片。');
      }
      final profile = await _auth.getUserProfile(user.$id);
      final navigator = navigatorKey.currentState;
      if (navigator == null) {
        return const AppVoiceActionResult.failure('目前無法開啟貼文頁。');
      }
      final completed = Completer<AppVoiceActionResult>();
      unawaited(
        navigator
            .push<bool>(
              AppPageRoute<bool>(
                builder: (_) => CreatePostPage(
                  userId: user.$id,
                  userName: profile.data['name']?.toString() ?? user.name,
                  userPhotoId: profile.data['photo_id']?.toString(),
                  initialRecentPhotoCount: positions == null
                      ? count.clamp(1, 5).toInt()
                      : null,
                  initialRecentPhotoPositions: positions,
                  onInitialRecentPhotoResult: (result) {
                    if (!completed.isCompleted) completed.complete(result);
                  },
                ),
              ),
            )
            .then((published) {
              if (published == true) AppVoiceSettingsSync.instance.changed();
              if (!completed.isCompleted) {
                completed.complete(
                  const AppVoiceActionResult.failure('貼文頁已關閉，沒有選取照片。'),
                );
              }
            }),
      );
      // Release the opening gate as soon as the page registers its voice scope;
      // the picker itself may remain open while another post command updates the
      // same draft.
      await _waitForPostPageScope();
      _releasePostPageOpening();
      return completed.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => const AppVoiceActionResult.failure('等待相簿權限或照片讀取逾時。'),
      );
    } finally {
      _releasePostPageOpening();
    }
  }

  Future<AppVoiceActionResult> _readUnifiedDigest() async {
    final reads = <({String label, Future<AppVoiceActionResult> future})>[];
    if (_preferences.allows('match_read')) {
      reads.add((label: '配對', future: _readDirectMatch('status')));
    }
    if (_preferences.allows('calendar_read')) {
      if (_preferences.allows('chat_list')) {
        reads.add((
          label: '約會',
          future: _sharedDateAction(
            const AppVoiceAction(
              actionId: 'local-digest-dates',
              intent: 'date.query',
              confirmed: true,
            ),
          ),
        ));
      }
      reads.add((label: '今日行程', future: _queryCalendar('today')));
    }
    if (_preferences.allows('chat_list')) {
      reads.add((label: '聯絡人', future: _listContacts()));
    }
    if (reads.isEmpty) {
      return const AppVoiceActionResult.failure(
        '目前沒有可用於待辦摘要的讀取權限。',
        errorCode: 'permission_denied',
      );
    }
    final results = await Future.wait(<Future<AppVoiceActionResult>>[
      for (final read in reads) read.future,
    ]);
    final sections = <String>[];
    var successes = 0;
    for (var index = 0; index < reads.length; index++) {
      final result = results[index];
      if (result.success) successes++;
      sections.add(
        '${reads[index].label}：${_shortVoiceText(result.message, 180)}',
      );
    }
    if (successes == 0) {
      return AppVoiceActionResult.failure(
        '待辦摘要暫時無法讀取。${sections.join('；')}',
        errorCode: 'network_error',
      );
    }
    return AppVoiceActionResult.success(
      '這是目前總覽：${sections.join('；')}',
      status: successes == results.length ? 'success' : 'needs_input',
      data: <String, dynamic>{
        'count': successes,
        'remaining': results.length - successes,
      },
    );
  }

  Future<AppVoiceActionResult> _searchApp(
    String query,
    List<String> domains,
  ) async {
    final cleanedQuery = query.trim();
    final requested = domains.toSet();
    if (cleanedQuery.isEmpty || requested.isEmpty) {
      return const AppVoiceActionResult.failure(
        '請提供搜尋內容與至少一個資料範圍。',
        errorCode: 'validation_failed',
      );
    }
    final reads = <({String domain, Future<AppVoiceActionResult> future})>[];
    final skipped = <String>[];
    void add(
      String domain,
      Iterable<String> permissions,
      Future<AppVoiceActionResult> Function() run,
    ) {
      if (!requested.contains(domain)) return;
      if (!permissions.every(_preferences.allows)) {
        skipped.add(domain);
        return;
      }
      reads.add((domain: domain, future: run()));
    }

    add('contacts', const <String>[
      'chat_list',
    ], () => _listContacts(cleanedQuery));
    add('calendar', const <String>[
      'calendar_read',
    ], () => _queryCalendar('upcoming', searchQuery: cleanedQuery));
    add(
      'shared_dates',
      const <String>['calendar_read', 'chat_list'],
      () => _sharedDateAction(
        const AppVoiceAction(
          actionId: 'local-search-dates',
          intent: 'date.query',
          confirmed: true,
        ),
      ),
    );
    add('memory', const <String>[
      'memory_read',
    ], () => _readMemories(cleanedQuery));
    add('matching', const <String>[
      'match_read',
    ], () => _readDirectMatch('status'));
    if (reads.isEmpty) {
      return const AppVoiceActionResult.failure(
        '搜尋範圍都尚未授權，沒有讀取任何 App 資料。',
        errorCode: 'permission_denied',
      );
    }
    final results = await Future.wait(<Future<AppVoiceActionResult>>[
      for (final read in reads) read.future,
    ]);
    final labels = <String, String>{
      'contacts': '聯絡人',
      'calendar': '行事曆',
      'shared_dates': '共同約會',
      'memory': '阿月記憶',
      'matching': '配對',
    };
    final sections = <String>[];
    var successes = 0;
    for (var index = 0; index < reads.length; index++) {
      final result = results[index];
      if (result.success) successes++;
      sections.add(
        '${labels[reads[index].domain] ?? reads[index].domain}：'
        '${_shortVoiceText(result.message, 180)}',
      );
    }
    final skippedText = skipped.isEmpty
        ? ''
        : '；未授權而略過：${skipped.map((item) => labels[item] ?? item).join('、')}';
    if (successes == 0) {
      return AppVoiceActionResult.failure(
        '目前搜尋不到可用結果。${sections.join('；')}$skippedText',
        errorCode: 'not_found',
      );
    }
    return AppVoiceActionResult.success(
      '以「${_shortVoiceText(cleanedQuery, 40)}」搜尋已授權資料：'
      '${sections.join('；')}$skippedText',
      status: successes == results.length && skipped.isEmpty
          ? 'success'
          : 'needs_input',
      data: <String, dynamic>{
        'count': successes,
        'remaining': results.length - successes + skipped.length,
      },
    );
  }

  Future<AppVoiceActionResult> _saveRoutine(
    Map<String, dynamic> arguments,
  ) async {
    final rawArguments = arguments['arguments'];
    final saved = await _preferences.saveRoutine(
      name: arguments['name']?.toString() ?? '',
      templateId: arguments['template_id']?.toString() ?? '',
      arguments: rawArguments is Map
          ? Map<String, dynamic>.from(rawArguments)
          : const <String, dynamic>{},
    );
    return saved
        ? AppVoiceActionResult.success(
            '已儲存捷徑「${arguments['name']}」，下次可直接說出這個名稱。',
          )
        : const AppVoiceActionResult.failure(
            '這個捷徑內容不符合安全模板。',
            errorCode: 'validation_failed',
          );
  }

  Future<AppVoiceActionResult> _deleteRoutine(String name) async {
    final deleted = await _preferences.deleteRoutine(name);
    return deleted
        ? AppVoiceActionResult.success('已刪除捷徑「$name」。')
        : const AppVoiceActionResult.failure(
            '找不到這個捷徑。',
            errorCode: 'not_found',
          );
  }

  Future<AppVoiceActionResult> _runRoutine(String name) async {
    final routine = _preferences.routineNamed(name);
    if (routine == null) {
      return const AppVoiceActionResult.failure(
        '找不到這個捷徑，可以先說「列出我的捷徑」。',
        errorCode: 'not_found',
      );
    }
    final template = routine['template_id']?.toString() ?? '';
    final rawArguments = routine['arguments'];
    final arguments = rawArguments is Map
        ? Map<String, dynamic>.from(rawArguments)
        : const <String, dynamic>{};
    switch (template) {
      case 'daily_briefing':
        return _readUnifiedDigest();
      case 'open_match_hub':
        if (!_preferences.allows('match_read')) {
          return const AppVoiceActionResult.failure(
            '這個捷徑需要配對讀取權限。',
            errorCode: 'permission_denied',
          );
        }
        return _readDirectMatch('hub');
      case 'open_calendar':
        if (!_preferences.allows('navigation')) {
          return const AppVoiceActionResult.failure(
            '這個捷徑需要 App 導覽權限。',
            errorCode: 'permission_denied',
          );
        }
        return _navigate('calendar');
      case 'search_app':
        return _searchApp(arguments['query']?.toString() ?? '', <String>[
          for (final item in arguments['domains'] as List? ?? const <dynamic>[])
            item.toString(),
        ]);
      case 'search_memory':
        if (!_preferences.allows('memory_read')) {
          return const AppVoiceActionResult.failure(
            '這個捷徑需要阿月記憶讀取權限。',
            errorCode: 'permission_denied',
          );
        }
        return _readMemories(arguments['query']?.toString() ?? '');
      default:
        return const AppVoiceActionResult.failure(
          '這個捷徑模板已不再支援。',
          errorCode: 'unsupported',
        );
    }
  }

  Future<AppVoiceActionResult> _setSetting(AppVoiceAction action) async {
    final key = action.arguments['key']?.toString() ?? '';
    final enabled = action.arguments['enabled'] == true;
    final user = await _auth.getCurrentUser();
    if (user == null) {
      return const AppVoiceActionResult.failure('需要先登入才能修改設定。');
    }
    final tab = await _openMainTab(3, '');
    if (!tab.success) return tab;
    await _animateVisibleAnchor('voice.setting.$key');
    switch (key) {
      case 'notifications.global':
        await PushNotificationService.instance.setPreference(
          scope: 'global',
          enabled: enabled,
        );
        if (enabled && !PushNotificationService.instance.health.ready) {
          await PushNotificationService.instance.requestPermissionAndRegister();
          if (!PushNotificationService.instance.health.ready) {
            return const AppVoiceActionResult.failure('通知尚未取得系統權限。');
          }
        }
        return _settingSuccess();
      case 'location.enabled':
        final ok = await DeviceLocationService.instance.setEnabled(
          user.$id,
          enabled,
        );
        if (!ok) {
          return const AppVoiceActionResult.failure('定位尚未取得系統權限或此裝置不支援。');
        }
        return _settingSuccess();
      case 'ai.proactive_care':
        await _matchmaking.updateSettings(
          userId: user.$id,
          proactiveCareEnabled: enabled,
          proactiveFrequency: enabled ? 'low' : 'none',
        );
        return _settingSuccess();
      case 'ui.liquid_glass':
        final context = navigatorKey.currentContext;
        if (context == null) {
          return const AppVoiceActionResult.failure('目前無法修改外觀設定。');
        }
        if (!context.mounted) {
          return const AppVoiceActionResult.failure('目前無法修改外觀設定。');
        }
        final theme = Provider.of<ThemeProvider>(context, listen: false);
        final previous = theme.enableLiquidGlass;
        await theme.setLiquidGlassEnabled(enabled);
        _showVisualUndo(
          label: '流體玻璃導覽列已更新',
          undo: () => theme.setLiquidGlassEnabled(previous),
        );
        return _settingSuccess();
      case 'ui.dark_mode':
        final context = navigatorKey.currentContext;
        if (context == null) {
          return const AppVoiceActionResult.failure('目前無法修改外觀設定。');
        }
        if (!context.mounted) {
          return const AppVoiceActionResult.failure('目前無法修改外觀設定。');
        }
        final theme = Provider.of<ThemeProvider>(context, listen: false);
        final previous = theme.otterDarkMode;
        await theme.setOtterDarkMode(enabled);
        _showVisualUndo(
          label: '深色模式已更新',
          undo: () => theme.setOtterDarkMode(previous),
        );
        return _settingSuccess();
      default:
        return const AppVoiceActionResult.failure('這項設定目前不支援語音調整。');
    }
  }

  Future<AppVoiceActionResult> _settingSuccess() {
    AppVoiceSettingsSync.instance.changed();
    return Future<AppVoiceActionResult>.value(
      const AppVoiceActionResult.success('設定已更新。'),
    );
  }

  void _showVisualUndo({
    required String label,
    required Future<void> Function() undo,
  }) {
    final messenger =
        PushNotificationService.instance.scaffoldMessengerKey.currentState;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(label),
        action: SnackBarAction(label: '復原', onPressed: () => unawaited(undo())),
      ),
    );
  }
}
