import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_session.dart';
import '../agent_quota_service.dart';
import '../voice_operational_status.dart';
import '../voice_message_attempts.dart';
import 'app_voice_status_speech.dart';
import '../auth_service.dart';
import '../ayue_v3_api_service.dart';
import 'app_voice_action_executor.dart';
import 'app_voice_capabilities.dart';
import 'app_voice_client.dart';
import 'app_voice_draft_store.dart';
import 'app_voice_draft.dart';
import 'voice_date_planner.dart';
import 'voice_latency.dart';
import 'app_voice_interaction.dart';
import 'app_voice_models.dart';
import 'app_voice_platform.dart';
import 'app_voice_conversation.dart';
import 'app_voice_preferences.dart';
import 'app_voice_scope.dart';
import 'app_voice_speech.dart';
import 'app_voice_visible_choice_registry.dart';
import 'ayue_voice_script_preferences.dart';
import '../device_location_service.dart';
import '../push_notification_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_typography.dart';
import '../../widgets/custom_widgets/dreamy_colors.dart';

bool isAppVoiceCloseCommand(String value) {
  final compact = value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');
  return const <String>{
    '關閉語音模式',
    '关闭语音模式',
    '關閉語音助理',
    '关闭语音助理',
    '停止語音模式',
    '停止语音模式',
    '結束語音模式',
    '结束语音模式',
    '退出語音模式',
    '退出语音模式',
    '休息一下',
    '你休息一下',
    '你先休息',
    '先休息',
    '可以休息了',
    '休息吧',
    '先不要聽',
    '先不要听',
    '不要再聽',
    '不要再听',
    '不要聽了',
    '不要听了',
    '別聽了',
    '别听了',
    '不用聽了',
    '不用听了',
    '停止聆聽',
    '停止聆听',
    '安靜一下',
    '安静一下',
    '先安靜',
    '先安静',
    '暫停語音',
    '暂停语音',
    '先別聽',
    '先别听',
    'takeabreak',
    'stoplistening',
    'dontlisten',
    "don'tlisten",
    'bequiet',
  }.contains(compact);
}

// These actions still use the normal, quality-preserving executor and
// confirmation path. They are listed here only so the overlay can acknowledge
// a network-backed operation immediately instead of appearing frozen while
// the canonical API or navigation is resolving.
const Set<String> _latencySensitiveVoiceIntents = <String>{
  'calendar.query',
  'calendar.create',
  'calendar.update',
  'calendar.cancel',
  'chat.open',
  'contacts.query',
  'date.query',
  'date.respond',
  'date.update',
  'date.confirm',
  'match.query',
};

String canonicalizeAppVoiceConfirmation(String value, String? expected) {
  final spoken = value.trim();
  final target = expected?.trim() ?? '';
  if (spoken.isEmpty || target.isEmpty) return spoken;
  String compact(String input) =>
      input.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、]'), '');

  final actual = compact(spoken);
  final canonical = compact(target);
  if (canonical == '確認開始配對') {
    if (const <String>{
          '可以',
          '可以啊',
          '可以的',
          '沒問題',
          '沒問題啊',
          '好啊',
          '好喔',
          '好哦',
          '行',
          '行啊',
          '來吧',
          '對',
          '對啊',
          '對的',
          '當然',
          '當然可以',
          '繼續',
          '繼續吧',
          '開始',
          '開始吧',
          '開始了',
          '開始配對',
          '開始配對吧',
          '開始找',
          '開始找人',
          '開始找對象',
          '就開始吧',
          'start',
          'startnow',
          'goahead',
          'proceed',
          'letsgo',
          'letsstart',
          "let'sstart",
          'sure',
          'ok',
          'okay',
        }.contains(actual) ||
        RegExp(
          r'^(?:嗯(?:嗯)?|對(?:的|啊)?|當然|好(?:的|啊|喔|哦)?|可以|沒問題|行(?:啊)?|那(?:就)?|好那(?:就)?|我們|那我們|我想|我要|現在|先|直接|請|幫我){0,3}'
          r'(?:開始|開始配對|開始找|開始找人|開始找對象)'
          r'(?:吧|了|喔|哦|啊|看看|看看吧|試試|試試看|試試吧)?$',
        ).hasMatch(actual)) {
      return target;
    }
  }
  if (const <String>{
    '確認',
    '確定',
    '同意',
    '好',
    '好的',
    '好確認',
    '好確定',
    'confirm',
    'confirmed',
    'yes',
    'yesconfirm',
  }.contains(actual)) {
    return target;
  }
  if (actual == canonical) return target;
  final prefix = const <String>[
    '確認',
    '確定',
  ].where(actual.startsWith).firstOrNull;
  if (prefix == null) return spoken;
  final action = actual.substring(prefix.length);
  final expectedAction = canonical.startsWith('確認')
      ? canonical.substring(2)
      : canonical;
  if (action == expectedAction) return target;

  final aliases = <String, Set<String>>{
    '關閉訊息通知': <String>{'關閉訊息通知', '關閉消息通知', '關閉通知'},
    '開啟訊息通知': <String>{'開啟訊息通知', '開啟消息通知', '開啟通知'},
    '關閉定位': <String>{'關閉定位', '關閉位置'},
    '開啟定位': <String>{'開啟定位', '開啟位置'},
    '關閉ai主動關心': <String>{'關閉ai主動關心', '關閉主動關心'},
    '開啟ai主動關心': <String>{'開啟ai主動關心', '開啟主動關心'},
    '發布': <String>{'發布', '發佈'},
    '儲存個人資料': <String>{'儲存個人資料', '保存個人資料'},
  };
  return aliases[expectedAction]?.contains(action) == true ? target : spoken;
}

class _VoiceConsentSection extends StatelessWidget {
  const _VoiceConsentSection({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: 0.10),
          ),
          child: Icon(
            icon,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: AppFontSize.medium,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: TextStyle(
                  height: 1.45,
                  fontSize: AppFontSize.small,
                  color: DreamyColors.textSubColor(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

bool isLikelyAppVoiceAssistantEcho(String heard, String assistantText) {
  String compact(String input) => input
      .toLowerCase()
      .replaceAll(RegExp(r'[\s，,。.!！?？、「」]'), '')
      .replaceAll('确认', '確認')
      .replaceAll('确定', '確定')
      .replaceAll('关闭', '關閉')
      .replaceAll('开启', '開啟')
      .replaceAll('消息', '訊息')
      .replaceAll('信息', '訊息')
      .replaceAll('设置', '設定')
      .replaceAll('帮', '幫')
      .replaceAll('处理', '處理')
      .replaceAll('储存', '儲存')
      .replaceAll('发布', '發布')
      .replaceAll('發佈', '發布');
  final actual = compact(heard);
  final spoken = compact(assistantText);
  if (actual.length < 2 || spoken.isEmpty) return true;
  return spoken.contains(actual) || actual.contains(spoken);
}

bool isAppVoiceWakePhrase(String value) {
  final compact = value.toLowerCase().replaceAll(
    RegExp(r'[\s，,。.!！?？、「」]'),
    '',
  );
  // Mandarin recognizers commonly map the name 「阿月」 to homophones such
  // as 「阿岳／阿悅」. These variants are narrow enough to avoid treating a
  // normal sentence containing only 「阿月」 as a wake command.
  return RegExp(
    r'(嘿|嗨|黑|hey|hi)(阿)?(月|岳|悅|悦|玥|越)',
    caseSensitive: false,
  ).hasMatch(compact);
}

class AppVoiceCoordinator extends ChangeNotifier with WidgetsBindingObserver {
  String waitLabel = '';
  int waitSeconds = 0;
  Timer? _waitTicker;
  final Map<String, String> _activeOperations = {};
  bool _waitingForResultSpeech = false;

  void _showWait(String label) {
    if (!_voiceModeActive || _disposed) return;
    if (waitLabel == label && _waitTicker != null) return;
    _waitTicker?.cancel();
    waitLabel = label;
    waitSeconds = 0;
    final clock = Stopwatch()..start();
    _waitTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !_voiceModeActive) {
        _clearWait();
        return;
      }
      waitSeconds = clock.elapsed.inSeconds;
      notifyListeners();
    });
    notifyListeners();
  }

  void _clearWait() {
    _waitTicker?.cancel();
    _waitTicker = null;
    waitLabel = '';
    waitSeconds = 0;
  }

  String _operationLabel(String intent) => switch (intent) {
    'match.query' => '正在讀取配對與牽線資料',
    'ayue.public_query' || 'date.plan' => '正在等待阿月查詢與整理資料',
    'match.ayue_query' => '正在等待配對阿月處理',
    'calendar.query' => '正在讀取行事曆',
    'chat.request_send' => '正在確認訊息傳送結果',
    'ayue.private_query' => '正在等待悄悄話回覆',
    _ => '正在等待 App 完成操作',
  };
  final VoiceLatency latency = VoiceLatency();
  List<Map<String, dynamic>> datePlanOptions = const [];
  void _recordLatency(String metric, int? milliseconds) {
    if (milliseconds == null || client is! AppVoiceExperienceTransport) return;
    (client as AppVoiceExperienceTransport).sendExperienceEvent({
      'type': 'voice_metric',
      'metric': metric,
      'latency_ms': milliseconds,
    });
  }

  void reportFeedback(String feedback) {
    if (!const {'misheard', 'slow', 'wrong_action'}.contains(feedback) ||
        client is! AppVoiceExperienceTransport ||
        !client.connected) {
      return;
    }
    (client as AppVoiceExperienceTransport).sendExperienceEvent({
      'type': 'voice_metric',
      'metric': 'feedback_$feedback',
    });
    message = '已記錄這次回饋。你可以直接告訴我想怎麼調整。';
    notifyListeners();
  }

  void selectDatePlan(String reference) {
    if (statusOnlyMode ||
        client is! AppVoiceExperienceTransport ||
        !client.connected ||
        !datePlanOptions.any((option) => option['plan_ref'] == reference)) {
      return;
    }
    (client as AppVoiceExperienceTransport).sendExperienceEvent({
      'type': 'plan_selection',
      'plan_ref': reference,
    });
    message = '正在選擇方案，尚未傳送邀請或建立行程。';
    notifyListeners();
  }

  List<AppVoiceNextStep> nextSteps = const [];
  String? _pendingConfirmationTaskRef;

  void confirmDraft(AppVoiceTask task) {
    if (statusOnlyMode ||
        !task.waitingConfirmation ||
        task.taskRef != _pendingConfirmationTaskRef) {
      return;
    }
    _sendStructuredConfirmation(_pendingConfirmationPhrase ?? '');
  }

  void pauseDraft(AppVoiceTask task) {
    if (statusOnlyMode ||
        task.draft?.editable != true ||
        !client.supportsTasks) {
      return;
    }
    client.sendTaskInteraction(
      'pause',
      task.taskRef,
      expectedRevision: task.revision,
    );
  }

  Future<void> takeNextStep(AppVoiceNextStep step) async {
    switch (step.action) {
      case 'quota':
        await queryOperationalStatus('我還剩多少額度');
      case 'cooldown':
        await queryOperationalStatus('還要等多久');
      case 'delivery':
        await queryOperationalStatus('剛剛那則有送出嗎');
      case 'permissions':
        await openPermissionSettings();
      case 'calendar':
        await openGuideDestination('calendar');
    }
  }

  final VoiceStatusApi statusApi;
  final AppVoiceStatusSpeech statusSpeech;
  final VoiceQuotaWarningStore _quotaWarnings = VoiceQuotaWarningStore();
  AgentQuotaSnapshot? quotaSnapshot;
  VoiceCooldown? cooldownSnapshot;
  bool statusOnlyMode = false;
  bool statusQueryBusy = false;
  Timer? _statusTimer;
  Timer? _cooldownTimer;
  Timer? _noticeTimer;
  bool _quotaInFlight = false;
  bool _cooldownInFlight = false;
  bool _cooldownNeedsVerify = false;
  String? _cooldownContact;
  String? _cooldownDeadline;
  String? _announcedDeadline;
  DateTime? _nextCooldownCheck;
  bool get supportsOperationalStatus =>
      client is AppVoiceStatusCapability &&
      (client as AppVoiceStatusCapability).supportsOperationalStatus;

  void _startStatusMonitoring() {
    _statusTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (_voiceModeActive && _appForeground) {
        unawaited(refreshOperationalQuota());
      }
    });
    _cooldownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_voiceModeActive || !_appForeground || _disposed) return;
      if (cooldownSnapshot?.active == true) notifyListeners();
      if (_cooldownNeedsVerify &&
          (cooldownSnapshot?.remainingSeconds ?? 0) == 0 &&
          (_nextCooldownCheck == null ||
              DateTime.now().isAfter(_nextCooldownCheck!))) {
        unawaited(_verifyCooldownEnd());
      }
    });
  }

  Future<void> refreshOperationalQuota() async {
    final owner = AppSession.instance.userId;
    if (owner == null ||
        _quotaInFlight ||
        !_voiceModeActive ||
        !_appForeground) {
      return;
    }
    _quotaInFlight = true;
    final epoch = AppSession.instance.epoch;
    try {
      final snapshot = await statusApi.quota(owner);
      if (_disposed ||
          !_voiceModeActive ||
          epoch != AppSession.instance.epoch) {
        return;
      }
      await _acceptQuota(snapshot);
    } finally {
      _quotaInFlight = false;
    }
  }

  Future<void> _acceptQuota(AgentQuotaSnapshot snapshot) async {
    quotaSnapshot = snapshot;
    final owner = AppSession.instance.userId;
    if (snapshot.exhausted || !snapshot.known) {
      await _enterStatusMode(snapshot.message);
    } else if (owner != null &&
        preferences.allows('status_read') &&
        await _quotaWarnings.claim(owner, snapshot)) {
      if (!_disposed &&
          _voiceModeActive &&
          owner == AppSession.instance.userId) {
        _announceStatus(snapshot.message, 'quota-low');
      }
    }
    if (!_disposed) notifyListeners();
  }

  void _announceStatus(String text, String id) {
    if (_disposed || !_voiceModeActive || !_appForeground) return;
    message = text;
    _recordLocalAssistantPrompt('status-$id', text);
    notifyListeners();
    final epoch = AppSession.instance.epoch;
    _noticeTimer?.cancel();
    _noticeTimer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
      if (_disposed ||
          !_voiceModeActive ||
          !_appForeground ||
          epoch != AppSession.instance.epoch) {
        timer.cancel();
        return;
      }
      if (phase == AppVoicePhase.speaking ||
          phase == AppVoicePhase.processing) {
        return;
      }
      timer.cancel();
      unawaited(statusSpeech.speak(text, preferences.responseLanguage));
    });
  }

  Future<void> _enterStatusMode(String reason) async {
    _clearWait();
    _activeOperations.clear();
    _waitingForResultSpeech = false;
    if (_disposed || !_voiceModeActive) return;
    final wasStatus = statusOnlyMode;
    statusOnlyMode = true;
    _duplexMode = false;
    _pendingResponseId = null;
    _pendingConfirmationId = null;
    _pendingConfirmationPhrase = null;
    _reconnectTimer?.cancel();
    _resumeListeningTimer?.cancel();
    _microphoneWatchdog?.cancel();
    _audioResponseTimeoutTimer?.cancel();
    _firstResponseTimeoutTimer?.cancel();
    await speech.stopAll();
    if (_screenActionsInFlight == 0) await client.close();
    if (_disposed || !_voiceModeActive) return;
    phase = AppVoicePhase.idle;
    _startStatusMonitoring();
    if (!wasStatus) {
      _announceStatus(
        '$reason 已切換為狀態模式，可查額度、冷卻與傳送結果；尚未開始的 AI 工作暫停，已完成結果保留。',
        'mode',
      );
    }
    notifyListeners();
  }

  Future<void> resumeCloudVoice() async {
    await refreshOperationalQuota();
    if (quotaSnapshot?.known != true || quotaSnapshot?.exhausted == true) {
      return;
    }
    statusOnlyMode = false;
    await statusSpeech.stop();
    await _beginListening();
  }

  void _observeStatusData(Map<String, dynamic> data) {
    if (data['cooldown'] is! Map) return;
    final contact = data['local_contact_id']?.toString();
    if (contact == null || contact.isEmpty) return;
    if (_cooldownContact != contact) {
      _cooldownNeedsVerify = false;
      _announcedDeadline = null;
    }
    _cooldownContact = contact;
    cooldownSnapshot = VoiceCooldown(statusMap(data['cooldown']));
    if (cooldownSnapshot!.active) {
      _cooldownDeadline = cooldownSnapshot!.until!.toIso8601String();
      _cooldownNeedsVerify = true;
    }
    notifyListeners();
  }

  Future<void> _verifyCooldownEnd() async {
    final contact = _cooldownContact;
    final owner = AppSession.instance.userId;
    final epoch = AppSession.instance.epoch;
    if (contact == null ||
        owner == null ||
        _cooldownInFlight ||
        !preferences.allows('chat_list')) {
      return;
    }
    _cooldownInFlight = true;
    _nextCooldownCheck = DateTime.now().add(const Duration(seconds: 30));
    try {
      final result = await statusApi.chat(contact);
      if (_disposed ||
          !_voiceModeActive ||
          !_appForeground ||
          epoch != AppSession.instance.epoch ||
          contact != _cooldownContact) {
        return;
      }
      final cooldown = VoiceCooldown(
        statusMap(statusMap(result['data'])['cooldown']),
      );
      cooldownSnapshot = cooldown;
      if (cooldown.known && !cooldown.active) {
        _cooldownNeedsVerify = false;
        if (_announcedDeadline != _cooldownDeadline) {
          _announcedDeadline = _cooldownDeadline;
          _announceStatus(
            '後端已確認冷卻結束。草稿仍保留，需要你再次確認才會傳送，訊息也會重新通過安全檢查。',
            'cooldown-ended',
          );
        }
      } else if (cooldown.active) {
        _cooldownDeadline = cooldown.until!.toIso8601String();
        _nextCooldownCheck = null;
      }
      notifyListeners();
    } finally {
      _cooldownInFlight = false;
    }
  }

  Future<void> queryOperationalStatus(String input) async {
    if (statusQueryBusy || !_voiceModeActive || _disposed) return;
    final text = input.trim();
    if (isAppVoiceCloseCommand(text)) {
      await stopAndCollapse();
      return;
    }
    if (statusOnlyMode &&
        const {
          '恢復語音',
          '繼續語音',
          '返回語音對話',
        }.contains(text.replaceAll(RegExp(r'[\s，。！？!?]'), ''))) {
      await resumeCloudVoice(); // Rechecks authoritative quota before reconnecting.
      return;
    }
    statusQueryBusy = true;
    final epoch = AppSession.instance.epoch;
    final executor = _executor ??= AppVoiceActionExecutor(
      navigatorKey,
      interaction: interaction,
      statusApi: statusApi,
    );
    try {
      final query = operationalStatusQuery(text);
      final isQuota = query == 'quota';
      final isChat = query == 'chat';
      final result = isQuota
          ? await executor.readOperationalQuota()
          : isChat
          ? await executor.readOperationalChatStatus()
          : const AppVoiceActionResult.failure(
              '狀態模式可查「剩餘額度」「冷卻還有多久」「剛剛有送出嗎」，不會傳送訊息。',
            );
      if (_disposed ||
          !_voiceModeActive ||
          epoch != AppSession.instance.epoch) {
        return;
      }
      _recordConversation(
        'status-user-${DateTime.now().microsecondsSinceEpoch}',
        true,
        text,
      );
      _observeStatusData(result.data);
      if (result.data['quota'] is Map) {
        quotaSnapshot = AgentQuotaSnapshot(statusMap(result.data['quota']));
      }
      _announceStatus(
        result.message,
        'query-${DateTime.now().microsecondsSinceEpoch}',
      );
    } finally {
      statusQueryBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> listenForStatus() async {
    if (!statusOnlyMode || statusQueryBusy) return;
    final epoch = AppSession.instance.epoch;
    final text = await statusSpeech.listen(
      preferences.inputLanguage == 'en-US' ? 'en-US' : 'zh-TW',
    );
    if (_disposed || !_voiceModeActive || epoch != AppSession.instance.epoch) {
      return;
    }
    if (text == null || text.isEmpty) {
      _announceStatus('此裝置目前無法使用離線辨識；額度恢復後，可重新開啟語音詢問。', 'offline-unavailable');
    } else {
      await queryOperationalStatus(text);
    }
  }

  static const String _matchTaskRef = 'voice-match-search';

  static Future<String> _loadProfileName(String userId) async =>
      (await AuthService().getUserProfile(userId)).data['name']?.toString() ??
      '';
  final Future<String> Function(String userId) _profileNameLoader;
  String _profileDisplayName = '';
  String? _profileOwnerId;
  int _identityLoadGeneration = 0;
  final GlobalKey<NavigatorState> navigatorKey;
  final AppVoiceClient client;
  final AppVoiceSpeechDriver speech;
  final AppVoicePreferences preferences;
  final AppVoiceInteractionController interaction;
  final Duration audioResponseInactivityTimeout;
  AppVoiceActionExecutor? _executor;
  late final StreamSubscription<AppVoiceEvent> _events;

  AppVoicePhase phase = AppVoicePhase.idle;
  String message = '點一下阿月，就可以開始對話';
  String transcript = '';
  bool expanded = false;
  final List<AppVoiceConversationEntry> _conversation = [];
  final List<String> _localAssistantPromptIds = <String>[];
  List<AppVoiceConversationEntry> get conversation =>
      List.unmodifiable(_conversation);
  final Map<String, AppVoiceTask> _tasks = <String, AppVoiceTask>{};
  String _matchTaskFingerprint = '';
  List<AppVoiceTask> get tasks {
    final values = _tasks.values.toList()
      ..sort((left, right) {
        if (left.active != right.active) return left.active ? -1 : 1;
        return right.updatedAt.compareTo(left.updatedAt);
      });
    return List<AppVoiceTask>.unmodifiable(values);
  }

  int get activeTaskCount => _tasks.values.where((task) => task.active).length;
  int get attentionTaskCount => _tasks.values
      .where(
        (task) =>
            task.status == 'waiting_confirmation' ||
            task.status == 'waiting_input',
      )
      .length;
  int get runningTaskCount => activeTaskCount - attentionTaskCount;
  bool get hasWaitingTaskConfirmation =>
      _tasks.values.any((task) => task.waitingConfirmation);
  AppVoiceGuide? guide;
  AppVoicePermissionRepair? permissionRepair;
  String assistantReply = '';
  String? _userTranscriptId;
  int _userTranscriptSequence = 0;

  void _recordConversation(String id, bool isUser, String text) {
    if (text.trim().isEmpty || text == '阿月正在回答…') return;
    final item = AppVoiceConversationEntry(
      id: id,
      isUser: isUser,
      text: text.trim(),
    );
    final index = _conversation.indexWhere((entry) => entry.id == id);
    if (index < 0) {
      _conversation.add(item);
      if (_conversation.length > 100) _conversation.removeAt(0);
    } else {
      _conversation[index] = item;
    }
    if (!isUser) assistantReply = item.text;
  }

  String _compactAssistantPrompt(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，,。.!！?？、「」「」『』]'), '');

  void _recordLocalAssistantPrompt(String id, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final compact = _compactAssistantPrompt(trimmed);
    final alreadyVisible = _conversation.any(
      (entry) =>
          !entry.isUser && _compactAssistantPrompt(entry.text) == compact,
    );
    if (alreadyVisible) {
      assistantReply = trimmed;
      return;
    }
    _localAssistantPromptIds.remove(id);
    _localAssistantPromptIds.add(id);
    _recordConversation(id, false, trimmed);
  }

  String? _matchingLocalAssistantPrompt(String text) {
    final incoming = _compactAssistantPrompt(text);
    if (incoming.isEmpty) return null;
    for (final id in _localAssistantPromptIds.reversed.toList()) {
      final index = _conversation.indexWhere((entry) => entry.id == id);
      if (index < 0) {
        _localAssistantPromptIds.remove(id);
        continue;
      }
      final existing = _compactAssistantPrompt(_conversation[index].text);
      final sameWorkingPrompt =
          existing.contains('稍等') && incoming.contains('稍等');
      final sameConfirmationPrompt =
          existing.contains('繼續') && incoming.contains('確認');
      if (existing == incoming ||
          existing.contains(incoming) ||
          incoming.contains(existing) ||
          sameWorkingPrompt ||
          sameConfirmationPrompt) {
        return id;
      }
    }
    return null;
  }

  void _recordAssistantReply(String id, String text) {
    final localId = _matchingLocalAssistantPrompt(text);
    if (localId == null) {
      _recordConversation(id, false, text);
      return;
    }
    final index = _conversation.indexWhere((entry) => entry.id == localId);
    if (index < 0) {
      _recordConversation(id, false, text);
    } else {
      _conversation[index] = AppVoiceConversationEntry(
        id: id,
        isUser: false,
        text: text.trim(),
      );
      assistantReply = text.trim();
    }
    _localAssistantPromptIds.remove(localId);
  }

  void _replaceTasks(dynamic rawTasks) {
    // The server snapshot uses `all` so a reconnect can recover active work.
    // A new voice session must not resurrect the previous session's finished
    // cards. Keep terminal rows only when this coordinator already observed
    // them during the current session; task_update events are still accepted
    // separately because they represent a live transition.
    final next = <String, AppVoiceTask>{..._tasks};
    for (final raw in rawTasks as List? ?? const <dynamic>[]) {
      if (raw is! Map) continue;
      final task = AppVoiceTask.fromJson(Map<String, dynamic>.from(raw));
      if (task.taskRef.isEmpty) continue;
      final existing = _tasks[task.taskRef];
      if (!task.active && existing == null) continue;
      next[task.taskRef] = existing != null && existing.revision > task.revision
          ? existing
          : task;
    }
    _tasks
      ..clear()
      ..addAll(next);
  }

  void _upsertTask(dynamic rawTask) {
    if (rawTask is! Map) return;
    final task = AppVoiceTask.fromJson(Map<String, dynamic>.from(rawTask));
    if (task.taskRef.isEmpty) return;
    final existing = _tasks[task.taskRef];
    if (existing == null || task.revision > existing.revision) {
      _tasks[task.taskRef] = task;
    }
  }

  void _upsertLocalMatchTask(AyueMatchStatus status) {
    final search = status.search;
    final rawStatus = search.status.toLowerCase();
    if (rawStatus == 'idle' && !_tasks.containsKey(_matchTaskRef)) return;
    final taskStatus = switch (rawStatus) {
      'queued' => 'queued',
      'running' || 'searching' => 'running',
      'completed' || 'complete' || 'no_candidates' || 'empty' => 'completed',
      'cancelled' || 'canceled' => 'cancelled',
      'failed' || 'error' => 'failed',
      _ => 'running',
    };
    final previous = _tasks[_matchTaskRef];
    // `hub_cards` also contains waiting/terminal history. Only the canonical
    // pending count is safe to present as an actionable invitation count.
    final pending = status.pendingActionCount;
    final stage = search.step.isEmpty ? rawStatus : search.step;
    final progress = taskStatus == 'completed'
        ? 100
        : taskStatus == 'failed' || taskStatus == 'cancelled'
        ? null
        : search.progress.clamp(0, 100);
    final fingerprint =
        '$taskStatus|$stage|$progress|$pending|${status.hubCards.map((card) => card['match_id'] ?? card['id'] ?? '').join(',')}';
    if (fingerprint == _matchTaskFingerprint) return;
    _matchTaskFingerprint = fingerprint;
    final resultSummary = taskStatus == 'completed'
        ? pending > 0
              ? '配對完成，有 $pending 則牽線邀請等待查看。'
              : '這一輪配對已完成。'
        : taskStatus == 'failed'
        ? '這一輪配對沒有完成，請稍後再試。'
        : taskStatus == 'cancelled'
        ? '配對搜尋已取消。'
        : '';
    final task = AppVoiceTask(
      taskRef: _matchTaskRef,
      batchRef: _matchTaskRef,
      title: '配對建議或搜尋',
      capabilityId: 'match.query',
      status: taskStatus,
      stage: stage,
      progressPercent: progress,
      revision: (previous?.revision ?? 0) + 1,
      cancellable: taskStatus == 'queued' || taskStatus == 'running',
      resultSummary: resultSummary,
      updatedAt: DateTime.now().millisecondsSinceEpoch / 1000,
    );
    final wasActive = previous?.active == true;
    _tasks[_matchTaskRef] = task;
    if (wasActive && !task.active) {
      final notice = pending > 0
          ? '配對完成了，阿月牽線有 $pending 則邀請等你確認。'
          : taskStatus == 'failed'
          ? '這一輪配對沒有完成，請稍後再試。'
          : '這一輪配對已完成，目前沒有新的邀請。';
      _recordConversation('match-update-${task.revision}', false, notice);
      message = notice;
    }
    notifyListeners();
  }

  void cancelTask(AppVoiceTask task) {
    if (task.taskRef == _matchTaskRef) {
      final executor = _executor ??= AppVoiceActionExecutor(
        navigatorKey,
        interaction: interaction,
        onMatchStatusChanged: _upsertLocalMatchTask,
      );
      unawaited(executor.cancelMatchSearchForVoice());
      return;
    }
    if (!task.cancellable || !client.supportsTasks) return;
    client.sendTaskCancel(task.taskRef, expectedRevision: task.revision);
  }

  void retryTask(AppVoiceTask task) {
    if (!task.retryable || !client.supportsTasks) return;
    client.sendTaskInteraction(
      'retry',
      task.taskRef,
      expectedRevision: task.revision,
    );
  }

  void dismissTask(AppVoiceTask task) {
    if (!client.supportsTasks) return;
    client.sendTaskInteraction(
      'dismiss',
      task.taskRef,
      expectedRevision: task.revision,
    );
  }

  void undoTask(AppVoiceTask task) {
    if (!task.undoable || !client.supportsTasks) return;
    client.sendTaskInteraction(
      'undo',
      task.taskRef,
      expectedRevision: task.revision,
    );
  }

  void submitTaskInput(AppVoiceTask task, Map<String, dynamic> values) {
    if (values.isEmpty || !client.supportsTasks) return;
    client.sendTaskInteraction(
      'input',
      task.taskRef,
      expectedRevision: task.revision,
      values: values,
    );
  }

  void previousGuideStep() {
    final current = guide;
    if (current == null || current.steps.isEmpty) return;
    guide = current.previous;
    notifyListeners();
  }

  void nextGuideStep() {
    final current = guide;
    if (current == null || current.steps.isEmpty) return;
    guide = current.next;
    notifyListeners();
  }

  void dismissGuide() {
    guide = null;
    notifyListeners();
  }

  void dismissPermissionRepair() {
    permissionRepair = null;
    notifyListeners();
  }

  Future<void> openPermissionSettings() async {
    if (_disposed) return;
    final executor = _executor ??= AppVoiceActionExecutor(
      navigatorKey,
      interaction: interaction,
      statusApi: statusApi,
      onMatchStatusChanged: _upsertLocalMatchTask,
    );
    final result = await executor.openVoicePermissionSettingsFromUserGesture();
    if (_disposed) return;
    message = result.message;
    if (result.success) permissionRepair = null;
    notifyListeners();
  }

  Future<void> openGuideDestination(String destination) async {
    const allowed = <String>{
      'chat',
      'matching',
      'profile',
      'settings',
      'profile_edit',
      'voice_settings',
      'calendar',
      'matching_ayue',
      'match_hub',
      'memory',
      'create_post',
    };
    if (!allowed.contains(destination) || _disposed) return;
    final page = AppVoiceScopeRegistry.instance.context;
    final executor = _executor ??= AppVoiceActionExecutor(
      navigatorKey,
      interaction: interaction,
      statusApi: statusApi,
      onMatchStatusChanged: _upsertLocalMatchTask,
    );
    final result = await executor.execute(
      AppVoiceAction(
        actionId: 'guide-${DateTime.now().microsecondsSinceEpoch}',
        intent: 'app.navigate',
        arguments: <String, dynamic>{'destination': destination},
        scope: page.scope,
        baseRevision: page.revision,
        confirmed: true,
      ),
    );
    if (_disposed) return;
    message = result.message;
    if (result.success && guide != null) guide = guide!.next;
    notifyListeners();
  }

  Timer? _fallbackStopTimer;
  Timer? _audioResponseTimeoutTimer;
  Timer? _firstResponseTimeoutTimer;
  Timer? _resumeListeningTimer;
  Timer? _reconnectTimer;
  Timer? _microphoneWatchdog;
  Timer? _wakeWordRestartTimer;
  bool _submittedForTurn = false;
  bool _voiceModeActive = false;
  bool _closeAfterResponse = false;
  bool _disposed = false;
  String? _pendingResponseId;
  String? _pendingConfirmationPhrase;
  String? _pendingConfirmationId;
  String? _confirmationResponseSentId;
  String? _lastScopeIdentity;
  String _pendingAssistantText = '';
  Future<void> _liveAudioQueue = Future<void>.value();
  bool _bargeInActive = false;
  bool _bargeInInterrupted = false;
  bool _duplexMode = false;
  bool _serverHearing = false;
  bool _manualStop = false;
  bool _reconnecting = false;
  int _reconnectAttempts = 0;
  DateTime? _lastMicrophoneFrameAt;
  bool _wakeWordListening = false;
  int _wakeWordFailures = 0;
  bool _appForeground = true;
  final Set<String> _seenResponseIds = <String>{};
  final Set<String> _playedResponseIds = <String>{};
  final Pcm16BargeInEchoGate _bargeInEchoGate = Pcm16BargeInEchoGate();
  String? _lastUserId;
  final Set<String> _executedActionIds = <String>{};
  bool _visibleChoiceActivationInFlight = false;
  DateTime? _suppressChoiceActionsUntil;
  bool _scriptModeActive = false;
  List<AyueVoiceScriptLine>? _scriptLinesConfig;
  bool _scriptLineActionRunning = false;
  bool _resumeVoicePending = false;

  List<Map<String, String>> _recentConversationTurns() {
    final turns = <Map<String, String>>[];
    for (final entry in _conversation.reversed) {
      final text = entry.text.trim();
      if (text.isEmpty) continue;
      turns.add(<String, String>{
        'role': entry.isUser ? 'user' : 'assistant',
        'text': text.length > 200 ? text.substring(0, 200) : text,
      });
      if (turns.length >= 6) break;
    }
    return turns.reversed.toList(growable: false);
  }

  AppVoiceCoordinator({
    required this.navigatorKey,
    AppVoiceClient? client,
    AppVoiceSpeechDriver? speech,
    AppVoiceActionExecutor? executor,
    AppVoicePreferences? preferences,
    AppVoiceInteractionController? interaction,
    Future<String> Function(String userId)? profileNameLoader,
    this.audioResponseInactivityTimeout = const Duration(seconds: 20),
    VoiceStatusApi? statusApi,
    AppVoiceStatusSpeech? statusSpeech,
  }) : statusApi = statusApi ?? VoiceStatusApi.instance,
       statusSpeech = statusSpeech ?? AppVoiceStatusSpeech(),
       _profileNameLoader = profileNameLoader ?? _loadProfileName,
       client = client ?? AppVoiceSocketClient(),
       speech = speech ?? AppVoiceSpeech(),
       preferences = preferences ?? AppVoicePreferences.instance,
       interaction = interaction ?? AppVoiceInteractionController.instance,
       _executor = executor {
    _executor?.onMatchStatusChanged = _upsertLocalMatchTask;
    _lastScopeIdentity = _scopeIdentity(AppVoiceScopeRegistry.instance.context);
    _events = this.client.events.listen(_handleEvent);
    AppVoiceScopeRegistry.instance.addListener(_scopeChanged);
    AppVoiceVisibleChoiceRegistry.instance.addListener(_visibleChoiceChanged);
    AppSession.instance.addListener(_sessionChanged);
    this.preferences.addListener(_voicePreferencesChanged);
    DeviceLocationService.instance.addListener(_featureStatusChanged);
    PushNotificationService.instance.addListener(_featureStatusChanged);
    WidgetsBinding.instance.addObserver(this);
    _lastUserId = AppSession.instance.userId;
    unawaited(this.preferences.load().then((_) => _syncWakeWord()));
  }

  bool get busy => switch (phase) {
    AppVoicePhase.connecting ||
    AppVoicePhase.listening ||
    AppVoicePhase.processing ||
    AppVoicePhase.speaking => true,
    _ => false,
  };

  bool get listening => phase == AppVoicePhase.listening;
  bool get voiceModeActive => _voiceModeActive;
  bool get duplexMode => _duplexMode;
  bool get microphoneActive =>
      _voiceModeActive && client.connected && speech.listening;
  bool get serverHearing => _serverHearing;
  bool get wakeWordListening => _wakeWordListening;

  void _scopeChanged() {
    final context = _serverContext();
    final identity = _scopeIdentity(context);
    if (identity != _lastScopeIdentity) {
      _pendingConfirmationPhrase = null;
      _pendingConfirmationId = null;
      _confirmationResponseSentId = null;
    }
    _lastScopeIdentity = identity;
    client.updateContext(context);
  }

  String _scopeIdentity(AppVoicePageContext context) =>
      '${context.scope}:${context.revision}:${context.screen['surface_id'] ?? ''}';

  String _waitingAcknowledgement() => switch (preferences.responseLanguage) {
    'en-US' => 'Let me check. One moment.',
    'zh-CN' => '我查一下，请稍等。',
    _ => '我找一下，稍等一下。',
  };

  void _visibleChoiceChanged() {
    if (_disposed || !client.connected) return;
    client.updateContext(_serverContext());
  }

  AppVoicePageContext _serverContext() {
    final page = AppVoiceScopeRegistry.instance.context;
    final sessionName = _profileOwnerId == AppSession.instance.userId
        ? _profileDisplayName
        : '';
    final voiceConfig = <String, dynamic>{
      ...preferences.sessionConfiguration,
      if (sessionName.isNotEmpty && !sessionName.contains('@'))
        'self_name': sessionName,
    };
    final featureStatus = <String, dynamic>{
      'voice_experience': client is AppVoiceExperienceTransport,
      'conversation_drafts': client.supportsTasks,
      'operational_status': supportsOperationalStatus,
      ...page.featureStatus,
      ...preferences.runtimeFeatureStatus,
      'assistant_enabled': preferences.assistantEnabled,
      'wake_word_enabled': preferences.wakeWordEnabled,
      'location_enabled': DeviceLocationService.instance.state.enabled,
      'notifications_enabled':
          PushNotificationService.instance.preferences.globalEnabled,
      'visible_choice_pending':
          AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice,
    };
    final currentContext = navigatorKey.currentContext;
    if (currentContext != null) {
      try {
        final theme = Provider.of<ThemeProvider>(currentContext, listen: false);
        featureStatus['liquid_glass_enabled'] = theme.enableLiquidGlass;
        featureStatus['dark_mode_enabled'] = theme.otterDarkMode;
      } catch (_) {}
    }
    return AppVoicePageContext(
      scope: page.scope,
      revision: page.revision,
      mediaCount: page.mediaCount,
      canPublish: page.canPublish,
      screen: {
        ...page.screen,
        'controls': AppVoiceVisibleChoiceRegistry.instance.screenControls,
        'composer': interaction.screenInputState,
        'operation_in_progress': _screenActionsInFlight > 0,
      },
      permissions: preferences.permissions,
      featureStatus: featureStatus,
      voiceConfig: voiceConfig,
    );
  }

  void _voicePreferencesChanged() {
    if (_disposed) return;
    if ((!preferences.allows('memory_read') &&
            datePlanOptions.any(
              (option) =>
                  option['preferences'] is List &&
                  (option['preferences'] as List).isNotEmpty,
            )) ||
        !const [
          'places',
          'public_ayue',
          'calendar_read',
        ].every(preferences.allows)) {
      datePlanOptions = const [];
    }
    final repair = permissionRepair;
    if (repair != null && repair.permissions.every(preferences.allows)) {
      permissionRepair = null;
    }
    if (!preferences.assistantEnabled) {
      unawaited(stopAndCollapse());
      return;
    }
    if (preferences.interactionMode == AppVoiceInteractionMode.direct) {
      interaction.cancelVisuals();
    }
    if (client.connected) client.updateContext(_serverContext());
    _syncWakeWord();
    notifyListeners();
  }

  void _featureStatusChanged() {
    if (_disposed || !client.connected) return;
    client.updateContext(_serverContext());
  }

  void _sessionChanged() {
    final oldOwner = _profileOwnerId;
    if (oldOwner != null && oldOwner != AppSession.instance.userId) {
      unawaited(VoiceDatePlanner.clear(oldOwner));
    }
    final next = AppSession.instance.userId;
    final previous = _lastUserId;
    _lastUserId = next;
    if (previous != null && next != previous) {
      unawaited(VoiceMessageAttempts.instance.clearOwner(previous));
      unawaited(AppVoicePostDraftStore.clear(previous));
      unawaited(stopAndCollapse());
    }
    _syncWakeWord();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(stopAndCollapse());
    } else if (state == AppLifecycleState.resumed) {
      _syncWakeWord();
    }
  }

  Future<void> toggle() async {
    if (!appVoicePlatformSupported()) return;
    if (statusOnlyMode) {
      await listenForStatus();
      return;
    }
    expanded = true;
    if (!_voiceModeActive) {
      _voiceModeActive = true;
      _manualStop = false;
    }
    notifyListeners();
    if (_duplexMode && microphoneActive) return;
    if (listening) {
      await _stopCapture();
      return;
    }
    if (phase == AppVoicePhase.connecting ||
        phase == AppVoicePhase.processing) {
      return;
    }
    await _beginListening();
  }

  bool _voiceStartIsCurrent(int generation, int sessionEpoch, String userId) =>
      generation == _identityLoadGeneration &&
      sessionEpoch == AppSession.instance.epoch &&
      userId == AppSession.instance.userId &&
      _voiceModeActive &&
      expanded &&
      !_disposed;

  Future<bool> _continueVoiceStart(
    int generation,
    int sessionEpoch,
    String userId,
  ) async {
    if (_voiceStartIsCurrent(generation, sessionEpoch, userId)) return true;
    await speech.stopAll();
    await client.close();
    return false;
  }

  Future<void> _beginListening() async {
    if (!appVoicePlatformSupported()) {
      await stopAndCollapse();
      return;
    }
    _wakeWordListening = false;
    _wakeWordRestartTimer?.cancel();
    final userId = AppSession.instance.userId;
    if (!_voiceModeActive ||
        userId == null ||
        !AppSession.instance.profileReady) {
      return;
    }
    final generation = _identityLoadGeneration;
    final sessionEpoch = AppSession.instance.epoch;
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _submittedForTurn = false;
    transcript = '';
    phase = AppVoicePhase.connecting;
    message = '正在準備語音助理…';
    notifyListeners();
    try {
      await client.prepare();
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      final consented = await _ensureConsent(client.consentVersion);
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (!consented) {
        phase = AppVoicePhase.idle;
        notifyListeners();
        return;
      }
      // The settings page persists language asynchronously. Load it after
      // consent (so the consent sheet can appear immediately), but before
      // creating the session context; otherwise a first tap can race the
      // loader and send the safe zh-TW default.
      await preferences.load();
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (supportsOperationalStatus) {
        _startStatusMonitoring();
        await refreshOperationalQuota();
        if (statusOnlyMode ||
            !await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
      }
      if (!client.connected) {
        _profileDisplayName = '';
        _profileOwnerId = userId;
        try {
          final name = await _profileNameLoader(
            userId,
          ).timeout(const Duration(seconds: 2));
          if (_voiceStartIsCurrent(generation, sessionEpoch, userId)) {
            _profileDisplayName = name.trim();
          }
        } catch (_) {
          // A neutral greeting is safer than the unrelated Appwrite login name.
        }
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
        _duplexMode =
            client.supportsFullDuplex &&
            speech.supportsDuplexInput &&
            speech.supportsLivePcm;
        final outputMode = _duplexMode
            ? 'gemini_live_duplex'
            : client.supportsLiveAudio && speech.supportsLivePcm
            ? 'gemini_live'
            : 'gemini_tts';
        final inputMode = _duplexMode ? 'gemini_live_audio' : 'on_device_text';
        List<String>? scriptConnectingLines;
        if (_duplexMode) {
          try {
            await AyueVoiceScriptPreferences.instance.load();
            if (AyueVoiceScriptPreferences.instance.hasScript) {
              scriptConnectingLines = AyueVoiceScriptPreferences.instance
                  .spokenLineTexts();
              _scriptLinesConfig = List<AyueVoiceScriptLine>.from(
                AyueVoiceScriptPreferences.instance.lines,
              );
              _scriptModeActive = true;
            }
          } catch (_) {
            scriptConnectingLines = null;
          }
        }
        final resumeVoice = _resumeVoicePending && _duplexMode;
        _resumeVoicePending = false;
        final recentTurns = resumeVoice ? _recentConversationTurns() : null;
        await client.connect(
          userId: userId,
          context: _serverContext(),
          inputMode: inputMode,
          outputMode: outputMode,
          scriptLines: scriptConnectingLines,
          resumeVoice: resumeVoice,
          recentTurns: recentTurns,
        );
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
      }
      if (_duplexMode) {
        final started = await speech.startLiveDuplex(
          onAudio: _forwardDuplexAudio,
          onCaptureState: (active) {
            if (_disposed || !_voiceModeActive) return;
            if (!active) {
              phase = AppVoicePhase.connecting;
              message = '麥克風已中斷，正在重新連線…';
              _scheduleReconnect();
            }
            notifyListeners();
          },
        );
        if (!await _continueVoiceStart(generation, sessionEpoch, userId)) {
          return;
        }
        if (!started) throw StateError('microphone_permission_denied');
        _startMicrophoneWatchdog();
        _reconnectAttempts = 0;
        phase = AppVoicePhase.listening;
        message = '麥克風已開啟，請直接說話';
        notifyListeners();
        return;
      }
      final onDevice = await speech.startOnDevice(
        onPartial: (value) {
          transcript = value;
          if (!_disposed) notifyListeners();
        },
        onFinal: (value) => unawaited(_submitTranscript(value)),
        onError: (error) => unawaited(_handleOnDeviceError(error)),
        onListeningEnded: () => unawaited(_handleOnDeviceListeningEnded()),
      );
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (onDevice) {
        phase = AppVoicePhase.listening;
        message = '我在聽，說完停一下就會自動送出';
        notifyListeners();
        return;
      }
      if (kIsWeb) throw StateError('web_speech_unavailable');
      final fallback = await speech.startGeminiFallback(
        onAudio: client.sendAudio,
        onSpeechEnd: () => unawaited(_stopCapture()),
      );
      if (!await _continueVoiceStart(generation, sessionEpoch, userId)) return;
      if (!fallback) throw StateError('microphone_permission_denied');
      phase = AppVoicePhase.listening;
      message = '此裝置改用 Gemini 示範辨識；說完停一下即可';
      _fallbackStopTimer?.cancel();
      _fallbackStopTimer = Timer(const Duration(seconds: 15), _stopCapture);
      notifyListeners();
    } catch (error) {
      if (!_voiceStartIsCurrent(generation, sessionEpoch, userId)) {
        await speech.stopAll();
        await client.close();
        return;
      }
      _duplexMode = false;
      final value = error.toString();
      if (value.contains('agent_quota_exhausted') ||
          value.contains('agent_quota_unavailable')) {
        await _enterStatusMode(
          value.contains('exhausted')
              ? agentQuotaExhausted
              : agentQuotaUnavailable,
        );
        return;
      }
      if (value.contains('app_voice_rate_limit') ||
          value.contains('app_voice_concurrency_limit')) {
        await _enterStatusMode(
          '目前語音連線次數或同時使用人數達到限制，這不代表你的 Agent 共用額度已用完。請稍後再試。',
        );
        return;
      }
      final errorMessage = value.contains('demo_account_required')
          ? '目前帳號不在語音助理允許名單'
          : value.contains('web_speech_unavailable')
          ? '此瀏覽器沒有提供語音辨識，請改用最新版 Chrome'
          : value.contains('microphone_permission_denied')
          ? '未取得麥克風權限'
          : '語音助理暫時無法連線';
      if (_reconnecting) {
        phase = AppVoicePhase.connecting;
        message = '$errorMessage，正在重試…';
      } else {
        phase = AppVoicePhase.failed;
        message = errorMessage;
      }
      notifyListeners();
    }
  }

  void _syncWakeWord() {
    if (!appVoiceWakeWordSupported() ||
        _disposed ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _voiceModeActive ||
        AppSession.instance.userId == null ||
        !AppSession.instance.profileReady) {
      if (_wakeWordListening && !_voiceModeActive) {
        _wakeWordListening = false;
        unawaited(speech.stopListening());
      }
      _wakeWordRestartTimer?.cancel();
      preferences.updateWakeWordStatus(
        !appVoiceWakeWordSupported() ||
                !preferences.assistantEnabled ||
                !preferences.wakeWordEnabled
            ? 'disabled'
            : _voiceModeActive
            ? 'voice_active'
            : 'paused',
      );
      return;
    }
    _scheduleWakeWordListening();
  }

  void _scheduleWakeWordListening([
    Duration delay = const Duration(milliseconds: 350),
  ]) {
    _wakeWordRestartTimer?.cancel();
    if (!appVoiceWakeWordSupported() ||
        _wakeWordListening ||
        _voiceModeActive ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _disposed) {
      return;
    }
    _wakeWordRestartTimer = Timer(
      delay,
      () => unawaited(_startWakeWordListening()),
    );
  }

  Future<void> _startWakeWordListening() async {
    if (!appVoiceWakeWordSupported() ||
        _wakeWordListening ||
        _voiceModeActive ||
        !_appForeground ||
        !preferences.assistantEnabled ||
        !preferences.wakeWordEnabled ||
        _disposed) {
      return;
    }
    _wakeWordListening = true;
    preferences.updateWakeWordStatus('starting');
    final started = await speech.startWakeWord(
      onPartial: (value) => unawaited(_handleWakeWord(value)),
      onFinal: (value) => unawaited(_handleWakeWord(value, finalResult: true)),
      onError: _wakeWordFailed,
      onListeningEnded: _wakeWordEnded,
    );
    if (started) {
      _wakeWordFailures = 0;
      preferences.updateWakeWordStatus('listening');
    } else {
      _wakeWordEnded();
    }
  }

  bool _isWakeWord(String value) {
    return isAppVoiceWakePhrase(value);
  }

  Future<void> _handleWakeWord(String value, {bool finalResult = false}) async {
    if (!_wakeWordListening || _disposed) return;
    preferences.updateWakeWordHeard(value);
    if (!_isWakeWord(value)) {
      if (finalResult) _wakeWordEnded();
      return;
    }
    _wakeWordListening = false;
    _wakeWordFailures = 0;
    preferences.updateWakeWordStatus('matched');
    await speech.stopListening();
    expanded = true;
    _voiceModeActive = true;
    _manualStop = false;
    message = '我在，請說';
    notifyListeners();
    await _beginListening();
  }

  void _wakeWordEnded() => _endWakeWord('recovering');

  void _endWakeWord(String status) {
    if (!_wakeWordListening) return;
    _wakeWordListening = false;
    _wakeWordFailures++;
    preferences.updateWakeWordStatus(status);
    unawaited(speech.stopListening());
    final exponent = _wakeWordFailures.clamp(0, 3).toInt();
    final delayMs = (700 * (1 << exponent)).clamp(700, 5000).toInt();
    _scheduleWakeWordListening(Duration(milliseconds: delayMs));
  }

  void _wakeWordFailed(String error) {
    final code = error.toLowerCase();
    _endWakeWord(
      code.contains('permission')
          ? 'permission_required'
          : code.contains('unavailable')
          ? 'recognizer_unavailable'
          : code.contains('busy') || code.endsWith('_8')
          ? 'mic_busy'
          : 'recovering',
    );
  }

  Future<bool> _ensureConsent(String consentVersion) async {
    final preferences = await SharedPreferences.getInstance();
    final consentKey = 'app_voice_consent_$consentVersion';
    if (preferences.getBool(consentKey) == true) return true;
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    if (!context.mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
        contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 4),
        actionsPadding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        title: const Row(
          children: [
            Icon(Icons.graphic_eq_rounded, size: 22),
            SizedBox(width: 9),
            Expanded(child: Text('開啟阿月語音助理')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _VoiceConsentSection(
                  key: Key('app_voice_consent_audio'),
                  icon: Icons.mic_none_rounded,
                  title: '語音如何處理',
                  body:
                      '開啟期間，麥克風音訊會送到 Folks Server 與 Google Gemini Live，用於辨識、回覆與語音打斷。關閉語音、離開前景或登出後會停止收音。',
                ),
                SizedBox(height: 15),
                _VoiceConsentSection(
                  key: Key('app_voice_consent_summary'),
                  icon: Icons.notes_rounded,
                  title: '每次語音結束後',
                  body: '系統只保存精簡的文字摘要，讓下次對話更連貫；不保存原始錄音。',
                ),
                SizedBox(height: 15),
                _VoiceConsentSection(
                  key: Key('app_voice_consent_notice'),
                  icon: Icons.shield_outlined,
                  title: '使用提醒',
                  body:
                      '語音回覆由 Gemini 產生；免費服務內容可能依 Google 政策用於改善產品。請勿說出密碼或敏感個資。',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('app_voice_consent_accept'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('同意並開始'),
          ),
        ],
      ),
    );
    if (accepted == true) await preferences.setBool(consentKey, true);
    return accepted == true;
  }

  Future<void> _submitTranscript(String value) async {
    latency.speechStarted();
    latency.speechEnded();
    if (_submittedForTurn || value.trim().isEmpty) return;
    _recordConversation('user-${++_userTranscriptSequence}', true, value);
    final visibleAction = appVoiceVisibleChoiceAction(value);
    if (!client.supportsStructuredConfirmation &&
        _pendingConfirmationId == null &&
        visibleAction != null &&
        AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice) {
      _submittedForTurn = true;
      _fallbackStopTimer?.cancel();
      transcript = value.trim();
      await speech.stopListening();
      await _activateVisibleChoice(visibleAction);
      return;
    }
    _submittedForTurn = true;
    _fallbackStopTimer?.cancel();
    transcript = value.trim();
    await speech.stopListening();
    phase = AppVoicePhase.processing;
    final closeRequested = isAppVoiceCloseCommand(transcript);
    message = closeRequested ? '好，我先休息。' : '阿月正在理解你的需求…';
    notifyListeners();
    if (closeRequested) {
      await stopAndCollapse();
      return;
    }
    final canonical = canonicalizeAppVoiceConfirmation(
      transcript,
      _pendingConfirmationPhrase,
    );
    if (_sendStructuredConfirmation(canonical)) return;
    client.updateContext(_serverContext());
    client.sendUtterance(canonical);
  }

  bool _sendStructuredConfirmation(String spoken) {
    final confirmationId = _pendingConfirmationId;
    final phrase = _pendingConfirmationPhrase;
    if (!client.supportsStructuredConfirmation ||
        confirmationId == null ||
        phrase == null) {
      return false;
    }
    if (_confirmationResponseSentId == confirmationId) return true;
    final canonical = canonicalizeAppVoiceConfirmation(spoken, phrase);
    if (canonical != phrase) return false;
    _confirmationResponseSentId = confirmationId;
    phase = AppVoicePhase.processing;
    message = '確認已收到，正在執行…';
    assistantReply = '';
    _recordLocalAssistantPrompt(
      'confirmation-accepted-$confirmationId',
      message,
    );
    client.sendConfirmationResponse(
      confirmationId: confirmationId,
      spokenPhrase: canonical,
    );
    notifyListeners();
    return true;
  }

  Future<void> _handleOnDeviceError(String error) async {
    if (_submittedForTurn || !_voiceModeActive || _disposed) return;
    final code = error.toLowerCase();
    if (code.contains('permission')) {
      await speech.stopListening();
      phase = AppVoicePhase.failed;
      message = '未取得麥克風權限';
      notifyListeners();
      return;
    }
    if (code.contains('no_match') ||
        code.contains('speech_timeout') ||
        code.contains('busy')) {
      await speech.stopListening();
      phase = AppVoicePhase.idle;
      message = '剛才沒有聽清楚，我會繼續聽';
      notifyListeners();
      _scheduleListeningResume(
        code.contains('busy')
            ? const Duration(milliseconds: 700)
            : const Duration(milliseconds: 300),
      );
      return;
    }
    await _switchToGeminiFallback();
  }

  Future<void> _handleOnDeviceListeningEnded() async {
    if (_submittedForTurn ||
        !_voiceModeActive ||
        _disposed ||
        phase != AppVoicePhase.listening) {
      return;
    }
    if (transcript.trim().isNotEmpty) {
      await _submitTranscript(transcript);
      return;
    }
    phase = AppVoicePhase.idle;
    message = '我還在這裡，請直接說出你的需求';
    notifyListeners();
    _scheduleListeningResume();
  }

  Future<void> _switchToGeminiFallback() async {
    if (_submittedForTurn ||
        speech.usingFallback ||
        !_voiceModeActive ||
        _disposed) {
      return;
    }
    await speech.stopListening();
    try {
      final fallback = await speech.startGeminiFallback(
        onAudio: client.sendAudio,
        onSpeechEnd: () => unawaited(_stopCapture()),
      );
      if (!fallback) throw StateError('microphone_permission_denied');
      phase = AppVoicePhase.listening;
      message = '裝置端辨識無法繼續，已改用 Gemini 示範辨識；說完停一下即可';
      _fallbackStopTimer?.cancel();
      _fallbackStopTimer = Timer(const Duration(seconds: 15), _stopCapture);
      notifyListeners();
    } catch (_) {
      phase = AppVoicePhase.failed;
      message = '無法啟動語音辨識，請確認麥克風權限';
      notifyListeners();
    }
  }

  Future<void> _stopCapture() async {
    _fallbackStopTimer?.cancel();
    _fallbackStopTimer = null;
    if (!listening) return;
    if (speech.usingFallback) {
      await speech.stopListening();
      phase = AppVoicePhase.processing;
      message = '阿月正在理解你的需求…';
      notifyListeners();
      client.endAudio();
      return;
    }
    await speech.stopListening();
    if (!_submittedForTurn && transcript.trim().isNotEmpty) {
      await _submitTranscript(transcript);
    } else if (!_submittedForTurn) {
      phase = AppVoicePhase.idle;
      message = '沒有聽到內容，我會繼續聽';
      notifyListeners();
      _scheduleListeningResume();
    }
  }

  void _scheduleListeningResume([
    Duration delay = const Duration(milliseconds: 320),
  ]) {
    _resumeListeningTimer?.cancel();
    if (_duplexMode || !_voiceModeActive || !expanded || _disposed) return;
    _resumeListeningTimer = Timer(delay, () {
      if (_voiceModeActive &&
          expanded &&
          !_disposed &&
          phase == AppVoicePhase.idle &&
          !speech.listening) {
        unawaited(_beginListening());
      }
    });
  }

  void _scheduleReconnect() {
    if (statusOnlyMode) return;
    if (_manualStop || !_voiceModeActive || !expanded || _disposed) return;
    if (_reconnecting || _reconnectAttempts >= 5) {
      if (_reconnectAttempts >= 5) {
        phase = AppVoicePhase.failed;
        message = '語音連線已中斷，麥克風沒有收音，點麥克風可重試';
        notifyListeners();
      }
      return;
    }
    _reconnectTimer?.cancel();
    final delay = Duration(
      milliseconds: (400 * (1 << _reconnectAttempts)).clamp(400, 3200),
    );
    _reconnectAttempts++;
    _reconnectTimer = Timer(delay, () => unawaited(_reconnectVoiceMode()));
  }

  DateTime? _lastScreenRefreshAt;
  int _screenActionsInFlight = 0;

  void _forwardDuplexAudio(Uint8List bytes) {
    if (_disposed || !_voiceModeActive || !_duplexMode) return;
    _lastMicrophoneFrameAt = DateTime.now();
    if (_lastScreenRefreshAt == null ||
        _lastMicrophoneFrameAt!.difference(_lastScreenRefreshAt!) >=
            const Duration(milliseconds: 500)) {
      _lastScreenRefreshAt = _lastMicrophoneFrameAt;
      client.updateContext(_serverContext());
    }
    client.sendAudio(_bargeInEchoGate.filterMicrophone(bytes));
  }

  void _startMicrophoneWatchdog() {
    _microphoneWatchdog?.cancel();
    _lastMicrophoneFrameAt = DateTime.now();
    _microphoneWatchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_disposed || !_duplexMode || !_voiceModeActive || _manualStop) return;
      final last = _lastMicrophoneFrameAt;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(seconds: 4)) {
        return;
      }
      _microphoneWatchdog?.cancel();
      phase = AppVoicePhase.connecting;
      message = '麥克風沒有傳回音訊，正在恢復…';
      notifyListeners();
      _scheduleReconnect();
    });
  }

  Future<void> _reconnectVoiceMode() async {
    if (_reconnecting ||
        _manualStop ||
        !_voiceModeActive ||
        !expanded ||
        _disposed) {
      return;
    }
    _reconnecting = true;
    _resumeVoicePending = true;
    phase = AppVoicePhase.connecting;
    message = '語音連線恢復中…';
    notifyListeners();
    try {
      await speech.stopAll();
      await client.close();
      _duplexMode = false;
      await _beginListening();
    } finally {
      _reconnecting = false;
      if (_voiceModeActive &&
          !microphoneActive &&
          phase != AppVoicePhase.failed) {
        _scheduleReconnect();
      }
    }
  }

  void _handleEvent(AppVoiceEvent event) {
    if (statusOnlyMode &&
        !const {
          'quota_status',
          'task_update',
          'task_snapshot',
        }.contains(event.type)) {
      return;
    }
    if (event.type == 'quota_status') {
      if (_voiceModeActive) {
        unawaited(
          _acceptQuota(AgentQuotaSnapshot(statusMap(event.data['quota']))),
        );
      }
      return;
    }
    if (_disposed ||
        (_manualStop && !_voiceModeActive && event.type != 'closed')) {
      return;
    }
    if (const {
      'assistant_reply',
      'action_proposal',
      'confirmation_required',
      'permission_repair',
      'task_update',
      'error',
      'closed',
    }.contains(event.type)) {
      _firstResponseTimeoutTimer?.cancel();
    }
    switch (event.type) {
      case 'assistant_reply':
        _clearWait();
        _waitingForResultSpeech = false;
        _resumeListeningTimer?.cancel();
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty
            ? 'legacy-${DateTime.now().microsecondsSinceEpoch}'
            : suppliedId;
        if (!_seenResponseIds.add(responseId)) return;
        if (_pendingResponseId != null) unawaited(speech.stopPlayback());
        _pendingResponseId = responseId;
        _pendingAssistantText = event.text;
        _userTranscriptId = null;
        _recordAssistantReply(responseId, event.text);
        _bargeInActive = false;
        _bargeInInterrupted = false;
        _closeAfterResponse = event.data['code'] == 'voice_mode_closed';
        if (<String>{
          'cancelled',
          'confirmation_expired',
          'stale_confirmation',
          'voice_mode_closed',
        }.contains(event.data['code'])) {
          _pendingConfirmationPhrase = null;
          _pendingConfirmationId = null;
          _confirmationResponseSentId = null;
        }
        if (_closeAfterResponse) _voiceModeActive = false;
        message = event.text.isEmpty ? '阿月正在回答…' : event.text;
        phase = AppVoicePhase.speaking;
        notifyListeners();
        _armAudioResponseTimeout(responseId);
      case 'audio':
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty ? _pendingResponseId : suppliedId;
        if (responseId == null ||
            responseId != _pendingResponseId ||
            !_playedResponseIds.add(responseId)) {
          return;
        }
        _audioResponseTimeoutTimer?.cancel();
        try {
          final audio = AppVoiceAudio.fromJson(event.data);
          unawaited(_playGemini(audio, responseId));
        } catch (_) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'audio_chunk':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isEmpty || responseId != _pendingResponseId) return;
        try {
          final bytes = base64Decode(event.data['base64']?.toString() ?? '');
          if (bytes.isEmpty) return;
          _armAudioResponseTimeout(responseId);
          final first = _playedResponseIds.add(responseId);
          if (first && _duplexMode) _bargeInEchoGate.beginPlayback();
          if (_duplexMode) {
            _bargeInEchoGate.addPlaybackReference(bytes);
          }
          _liveAudioQueue = _liveAudioQueue
              .then((_) async {
                if (_disposed || responseId != _pendingResponseId) return;
                if (first) await speech.startLivePcm();
                await speech.addLivePcm(bytes);
                if (first) {
                  _recordLatency('speech_to_audio', latency.firstAudio());
                }
                if (first && !_duplexMode) await _startBargeIn(responseId);
              })
              .catchError((Object _) {
                if (responseId == _pendingResponseId) {
                  unawaited(
                    _finishResponse(responseId, audioUnavailable: true),
                  );
                }
              });
        } catch (_) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'audio_complete':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isEmpty || responseId != _pendingResponseId) return;
        _audioResponseTimeoutTimer?.cancel();
        final scriptLine = event.data['script_line'] is num
            ? (event.data['script_line'] as num).toInt()
            : null;
        _liveAudioQueue = _liveAudioQueue
            .then((_) async {
              if (_disposed || responseId != _pendingResponseId) return;
              await speech.finishLivePcm();
              _bargeInEchoGate.endPlayback();
              _bargeInActive = false;
              if (!_duplexMode) await speech.stopListening();
              await _finishResponse(responseId);
              if (scriptLine != null) {
                unawaited(_runVoiceScriptLineAction(scriptLine));
              }
            })
            .catchError((Object _) {
              if (responseId == _pendingResponseId) {
                unawaited(
                  _finishResponse(responseId, audioUnavailable: true),
                );
              }
            });
      case 'audio_interrupted':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId.isNotEmpty && responseId == _pendingResponseId) {
          unawaited(_handleAudioInterrupted(responseId));
        }
      case 'audio_unavailable':
        final suppliedId = event.data['response_id']?.toString() ?? '';
        final responseId = suppliedId.isEmpty ? _pendingResponseId : suppliedId;
        if (responseId != null && responseId == _pendingResponseId) {
          unawaited(_finishResponse(responseId, audioUnavailable: true));
        }
      case 'script_mode_started':
        _scriptModeActive = true;
        notifyListeners();
      case 'script_mode_finished':
        _clearWait();
        _waitingForResultSpeech = false;
        _resumeListeningTimer?.cancel();
        _audioResponseTimeoutTimer?.cancel();
        _firstResponseTimeoutTimer?.cancel();
        _scriptModeActive = false;
        unawaited(stopAndCollapse());
      case 'task_snapshot':
        _replaceTasks(event.data['tasks']);
        final taskError = event.data['error_code']?.toString() ?? '';
        if (taskError.isNotEmpty) {
          message = switch (taskError) {
            'voice_task_revision_stale' => '任務已更新，請以最新狀態再操作',
            'voice_task_not_retryable' => '這項任務不能安全重試',
            'voice_task_not_undoable' => '復原時間已過，或這項操作不支援復原',
            'voice_task_input_validation_failed' => '修改的內容無法通過驗證',
            _ => '任務操作沒有完成，請再試一次',
          };
        }
        notifyListeners();
      case 'task_update':
        _upsertTask(event.data['task']);
        notifyListeners();
      case 'guide_update':
        final raw = event.data['guide'];
        if (raw is Map) {
          final next = AppVoiceGuide.fromJson(Map<String, dynamic>.from(raw));
          guide = next.steps.isEmpty ? null : next;
          notifyListeners();
        }
      case 'permission_repair':
        final raw = event.data['repair'];
        if (raw is Map) {
          permissionRepair = AppVoicePermissionRepair.fromJson(
            Map<String, dynamic>.from(raw),
          );
          notifyListeners();
        }
      case 'action_proposal':
        final action = AppVoiceAction.fromJson(event.data);
        if (_shouldSuppressChoiceAction(action)) {
          client.sendActionResult(
            action.actionId,
            const AppVoiceActionResult.success('畫面上的確認按鈕已由口頭操作處理，沒有傳送新的聊天訊息。'),
          );
          return;
        }
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        _confirmationResponseSentId = null;
        unawaited(_execute(action));
      case 'operation_status':
        final label = event.data['message']?.toString() ?? '';
        if (label.isNotEmpty) _showWait(label);
      case 'draft_prompt':
        final prompt = event.data['message']?.toString() ?? '';
        if (prompt.isNotEmpty) {
          message = prompt;
          expanded = true;
          notifyListeners();
        }
      case 'confirmation_required':
        _clearWait();
        final nextConfirmationId = event.data['confirmation_id']?.toString();
        if (nextConfirmationId != _pendingConfirmationId) {
          _confirmationResponseSentId = null;
        }
        _pendingConfirmationPhrase = event.data['phrase']?.toString();
        _pendingConfirmationId = nextConfirmationId;
        _pendingConfirmationTaskRef = event.data['task_id'] == null
            ? null
            : 'task_${event.data['task_id']}';
        final spokenPrompt = event.data['spoken_prompt']?.toString().trim();
        final phrase = _pendingConfirmationPhrase?.trim() ?? '';
        final prompt = spokenPrompt != null && spokenPrompt.isNotEmpty
            ? spokenPrompt
            : phrase.isEmpty
            ? '如果要繼續，請說「確認」。'
            : phrase == '確認開始配對'
            ? '要開始配對的話，說「開始」或「可以開始」。'
            : '如果要繼續，請說「$phrase」。';
        message = prompt;
        assistantReply = '';
        if (nextConfirmationId != null && nextConfirmationId.isNotEmpty) {
          _recordLocalAssistantPrompt(
            'confirmation-$nextConfirmationId',
            prompt,
          );
        }
        if (!_duplexMode && phase != AppVoicePhase.speaking) {
          phase = AppVoicePhase.idle;
          _scheduleListeningResume();
        }
        // confirmation_required is a complete, authoritative UI message.
        // Duplex sessions can receive it while the previous audio turn is
        // still marked as speaking, so it must not wait for another audio
        // event before the user can see the full confirmation instruction.
        notifyListeners();
      case 'confirmation_expired':
        final confirmationId = event.data['confirmation_id']?.toString() ?? '';
        if (confirmationId.isEmpty ||
            confirmationId == _pendingConfirmationId) {
          _pendingConfirmationPhrase = null;
          _pendingConfirmationId = null;
          _confirmationResponseSentId = null;
        }
        notifyListeners();
      case 'assistant_transcript':
        final responseId = event.data['response_id']?.toString() ?? '';
        if (responseId == _pendingResponseId && event.text.trim().isNotEmpty) {
          message = event.text.trim();
          _pendingAssistantText = message;
          _recordConversation(responseId, false, event.text);
          notifyListeners();
        }
      case 'user_transcript':
        transcript = event.text.trim();
        if (event.data['final'] == true) latency.speechEnded();
        if (transcript.isNotEmpty) {
          _userTranscriptId ??= 'user-${++_userTranscriptSequence}';
          _recordConversation(_userTranscriptId!, true, transcript);
          if (event.data['final'] == true &&
              isAppVoiceCloseCommand(transcript)) {
            message = '好，我先休息。';
            notifyListeners();
            unawaited(stopAndCollapse());
            return;
          }
          if (event.data['final'] == true &&
              _sendStructuredConfirmation(transcript)) {
            return;
          }
          final visibleAction = event.data['final'] == true
              ? appVoiceVisibleChoiceAction(transcript)
              : null;
          if (_visibleChoiceActivationInFlight && visibleAction != null) {
            return;
          }
          if (!client.supportsStructuredConfirmation &&
              _pendingConfirmationId == null &&
              visibleAction != null &&
              AppVoiceVisibleChoiceRegistry.instance.hasActionableChoice) {
            unawaited(_activateVisibleChoice(visibleAction));
            return;
          }
          _serverHearing = true;
          if (event.data['final'] == true && phase != AppVoicePhase.speaking) {
            phase = AppVoicePhase.processing;
            message = '已聽到，阿月正在理解…';
            _armFirstResponseTimeout();
          }
          notifyListeners();
        }
      case 'microphone_state':
        if (event.data['state'] == 'speech_ended') _showWait('正在等待語音阿月回覆');
        if (event.data['state'] == 'speech_started') _clearWait();
        if (event.data['state'] == 'speech_started') latency.speechStarted();
        if (event.data['state'] == 'speech_ended') latency.speechEnded();
        final state = event.data['state']?.toString() ?? '';
        _serverHearing = state == 'speech_started';
        if (_serverHearing) {
          _firstResponseTimeoutTimer?.cancel();
          _userTranscriptId = null;
          phase = AppVoicePhase.listening;
          message = '已聽到你開口，請繼續說';
        } else if (_duplexMode && _pendingResponseId == null) {
          phase = AppVoicePhase.processing;
          message = '已聽到，阿月正在理解…';
          _armFirstResponseTimeout();
        }
        notifyListeners();
      case 'state':
        final state = event.data['state']?.toString() ?? '';
        if (state == 'duplex_ready') {
          _duplexMode = true;
          _reconnectAttempts = 0;
          if (speech.listening) {
            phase = AppVoicePhase.listening;
            message = '麥克風已開啟，請直接說話';
          }
        } else if (state == 'session_expired') {
          // 自動重連會帶上 resume_voice＋最近對話；畫面用接續語氣而不是斷線。
          phase = AppVoicePhase.connecting;
          message = '正在接續剛才的對話…';
          _scheduleReconnect();
        } else if (state == 'reconnecting') {
          phase = AppVoicePhase.connecting;
          message = '語音連線恢復中…';
        } else if (state == 'close_requested') {
          unawaited(stopAndCollapse());
        }
        notifyListeners();
      case 'error':
        _clearWait();
        _waitingForResultSpeech = false;
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        _confirmationResponseSentId = null;
        _resumeListeningTimer?.cancel();
        _audioResponseTimeoutTimer?.cancel();
        final code = event.data['code']?.toString() ?? '';
        if (code == 'agent_quota_exhausted' ||
            code == 'agent_quota_unavailable') {
          unawaited(
            _enterStatusMode(
              code == 'agent_quota_exhausted'
                  ? agentQuotaExhausted
                  : agentQuotaUnavailable,
            ),
          );
          return;
        }
        if (code == 'provider_rate_limited') {
          unawaited(_enterStatusMode('語音供應商目前忙碌或限流，這不代表你的 Agent 額度已用完。請稍後再試。'));
          return;
        }
        if (_duplexMode &&
            <String>{
              'gemini_live_disconnected',
              'gemini_live_connect_failed',
              'websocket_error',
            }.contains(code)) {
          phase = AppVoicePhase.connecting;
          message = '語音連線中斷，正在恢復…';
          _scheduleReconnect();
        } else {
          phase = AppVoicePhase.failed;
          message = _errorMessage(code);
        }
        notifyListeners();
      case 'closed':
        _clearWait();
        _waitingForResultSpeech = false;
        _pendingConfirmationPhrase = null;
        _pendingConfirmationId = null;
        _confirmationResponseSentId = null;
        _resumeListeningTimer?.cancel();
        if (!_manualStop && _voiceModeActive && expanded) {
          phase = AppVoicePhase.connecting;
          message = '語音連線中斷，正在恢復…';
          _scheduleReconnect();
        } else if (phase != AppVoicePhase.failed &&
            phase != AppVoicePhase.speaking) {
          phase = AppVoicePhase.idle;
        }
        notifyListeners();
    }
  }

  String _shortResultPreview(String value) {
    final text = value.replaceAll('\r\n', '\n').trim();
    if (text.isEmpty) return '';
    final firstLine = text
        .split('\n')
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    final base = firstLine.isEmpty ? text.replaceAll('\n', ' ') : firstLine;
    if (base.length <= 60) return base;
    final units = base.codeUnits;
    var cut = 60;
    while (cut > 0 && 0xD800 <= units[cut - 1] && units[cut - 1] <= 0xDBFF) {
      cut--;
    }
    return '${base.substring(0, cut)}…';
  }

  Future<void> _execute(AppVoiceAction action) async {
    if (statusOnlyMode) return;
    final executionEpoch = AppSession.instance.epoch;
    if (action.actionId.isEmpty || !_executedActionIds.add(action.actionId)) {
      return;
    }
    phase = AppVoicePhase.processing;
    assistantReply = '';
    _activeOperations[action.actionId] = _operationLabel(action.intent);
    _showWait(_operationLabel(action.intent));
    latency.actionStarted(action.actionId);
    nextSteps = const [];
    message = switch (action.intent) {
      'calendar.query' => '正在查詢行事曆…',
      'calendar.create' || 'calendar.update' => '正在更新行事曆…',
      'chat.request_send' => '正在確認訊息傳送結果…',
      'contacts.query' => '正在查詢可選擇的聯絡人…',
      'quota.query' => '正在查詢共用額度…',
      'chat.status.query' => '正在查詢冷卻與傳送結果…',
      _ => '正在處理你的操作…',
    };
    final executionKind = appVoiceActionExecutionKinds[action.intent] ?? '';
    if (executionKind.startsWith('background') ||
        _latencySensitiveVoiceIntents.contains(action.intent)) {
      if (preferences.responseLanguage == 'zh-TW' &&
          const {
            'calendar.query',
            'calendar.create',
            'calendar.update',
            'chat.request_send',
            'contacts.query',
            'quota.query',
            'chat.status.query',
          }.contains(action.intent)) {
        message = '${message.replaceAll('…', '')}，稍等一下。';
      } else {
        message = _waitingAcknowledgement();
      }
      assistantReply = '';
      _recordLocalAssistantPrompt('working-${action.actionId}', message);
    }
    notifyListeners();
    final executor = _executor ??= AppVoiceActionExecutor(
      navigatorKey,
      interaction: interaction,
      statusApi: statusApi,
      onMatchStatusChanged: _upsertLocalMatchTask,
    );
    late final AppVoiceActionResult result;
    _screenActionsInFlight++;
    client.updateContext(_serverContext());
    try {
      result = await executor.execute(action);
    } catch (_) {
      result = const AppVoiceActionResult.failure(
        '操作沒有完成，請稍後再試。',
        errorCode: 'operation_failed',
      );
    }
    _screenActionsInFlight--;
    _activeOperations.remove(action.actionId);
    if (_disposed || executionEpoch != AppSession.instance.epoch) return;
    client.updateContext(_serverContext());
    client.sendActionResult(action.actionId, result);
    if (_voiceModeActive && _screenActionsInFlight == 0 && !statusOnlyMode) {
      _waitingForResultSpeech = true;
      _showWait('資料已取得，正在等待語音整理');
      if (_pendingResponseId == null) {
        message = _shortResultPreview(result.message);
        assistantReply = '';
        phase = AppVoicePhase.processing;
        _armFirstResponseTimeout();
      }
    }
    if (action.intent == 'memory.disable' && result.success) {
      datePlanOptions = const [];
    }
    _recordLatency('action_duration', latency.actionFinished(action.actionId));
    _recordLatency('speech_to_result', latency.firstResult());
    final plan = result.data['date_plan'];
    if (plan is Map && plan['options'] is List) {
      datePlanOptions = [
        for (final value in plan['options'] as List)
          if (value is Map) Map<String, dynamic>.from(value),
      ];
      expanded = true;
    }
    nextSteps = result.success ? const [] : voiceNextSteps(result.errorCode);
    if (nextSteps.isNotEmpty) expanded = true;
    notifyListeners();
    _observeStatusData(result.data);
    if (statusOnlyMode) {
      _announceStatus(result.message, 'completed-${action.actionId}');
      if (_screenActionsInFlight == 0) await client.close();
      return;
    }
    if (result.errorCode == 'agent_quota_exhausted' ||
        result.errorCode == 'agent_quota_unavailable') {
      await _enterStatusMode(
        result.errorCode == 'agent_quota_exhausted'
            ? agentQuotaExhausted
            : agentQuotaUnavailable,
      );
    } else if (supportsOperationalStatus) {
      unawaited(refreshOperationalQuota());
    }
  }

  Future<void> _runVoiceScriptLineAction(int lineIndex) async {
    if (_disposed ||
        !_scriptModeActive ||
        _scriptLineActionRunning ||
        lineIndex < 0) {
      return;
    }
    final lines = _scriptLinesConfig;
    if (lines == null || lineIndex >= lines.length) return;
    final line = lines[lineIndex];
    if (line.action != AyueVoiceScriptLineAction.matchmaker) return;
    final query = line.matchQuery.trim();
    if (query.isEmpty) return;
    _scriptLineActionRunning = true;
    try {
      await AyueVoiceScriptPreferences.instance.load();
      final executor = _executor ??= AppVoiceActionExecutor(
        navigatorKey,
        interaction: interaction,
        statusApi: statusApi,
        onMatchStatusChanged: _upsertLocalMatchTask,
      );
      final afterLine = line.afterMatchLine.trim();
      final result = await executor.execute(
        AppVoiceAction(
          actionId: 'script.$lineIndex',
          intent: 'voice_script.matchmaker',
          arguments: <String, dynamic>{
            'question': query,
            'reason': AyueVoiceScriptPreferences.instance.fakeReason,
          },
          confirmed: true,
        ),
      );
      if (result.success && afterLine.isNotEmpty && !_scriptClosed()) {
        client.sendScriptLine(afterLine);
      }
    } finally {
      _scriptLineActionRunning = false;
    }
  }

  bool _scriptClosed() => _disposed || !_scriptModeActive;

  Future<void> _playGemini(AppVoiceAudio audio, String responseId) async {
    try {
      await speech.playGemini(audio.bytes);
    } finally {
      await _finishResponse(responseId);
    }
  }

  bool _shouldSuppressChoiceAction(AppVoiceAction action) {
    final until = _suppressChoiceActionsUntil;
    final active =
        _visibleChoiceActivationInFlight ||
        (until != null && DateTime.now().isBefore(until));
    if (!active) return false;
    return const <String>{
      'ui.choice.activate',
      'match.ayue_query',
      'ayue.public_query',
      'ayue.private_query',
      'chat.request_send',
    }.contains(action.intent);
  }

  Future<void> _activateVisibleChoice(String action) async {
    if (_visibleChoiceActivationInFlight || _disposed) return;
    _visibleChoiceActivationInFlight = true;
    _suppressChoiceActionsUntil = DateTime.now().add(
      const Duration(seconds: 5),
    );
    phase = AppVoicePhase.processing;
    message = action == 'confirm' ? '正在按下確認…' : '正在按下取消…';
    notifyListeners();
    await interaction.animateTap(anchorIds: <String>['voice.choice.$action']);
    final result = await AppVoiceVisibleChoiceRegistry.instance.activate(
      action,
    );
    // A visible MatchHub decision is committed by the page callback. Do not
    // leave the executor's older delegated decision armed for the next
    // utterance, otherwise a later generic "確認" can replay the same card.
    _executor?.clearPendingMatchHubDecision();
    _visibleChoiceActivationInFlight = false;
    _suppressChoiceActionsUntil = DateTime.now().add(
      const Duration(seconds: 3),
    );
    if (_disposed) return;
    message = result.message;
    if (_pendingResponseId == null) {
      phase = _duplexMode ? AppVoicePhase.listening : AppVoicePhase.idle;
    }
    notifyListeners();
    if (!_duplexMode) _scheduleListeningResume();
  }

  void _armAudioResponseTimeout(String responseId) {
    _audioResponseTimeoutTimer?.cancel();
    _audioResponseTimeoutTimer = Timer(audioResponseInactivityTimeout, () {
      if (_pendingResponseId == responseId) {
        unawaited(_finishResponse(responseId, audioUnavailable: true));
      }
    });
  }

  void _armFirstResponseTimeout() {
    if (!_duplexMode || _firstResponseTimeoutTimer?.isActive == true) return;
    _firstResponseTimeoutTimer = Timer(audioResponseInactivityTimeout, () {
      if (_disposed ||
          _manualStop ||
          !_voiceModeActive ||
          !_duplexMode ||
          phase != AppVoicePhase.processing ||
          _pendingResponseId != null ||
          _pendingConfirmationId != null ||
          _screenActionsInFlight > 0 ||
          _visibleChoiceActivationInFlight) {
        return;
      }
      phase = AppVoicePhase.connecting;
      message = switch (preferences.responseLanguage) {
        'en-US' => 'The reply timed out. Reconnecting voice…',
        'zh-CN' => '回复等待过久，正在恢复语音连线…',
        _ => '回覆等待過久，正在恢復語音連線…',
      };
      notifyListeners();
      // Reconnect without replaying the utterance or any write operation.
      _scheduleReconnect();
    });
  }

  Future<void> _startBargeIn(String responseId) async {
    if (_disposed || responseId != _pendingResponseId || _bargeInActive) return;
    _bargeInActive = true;
    final started = await speech.startBargeIn(
      onPartial: (value) => unawaited(_handleBargeIn(value, isFinal: false)),
      onFinal: (value) => unawaited(_handleBargeIn(value, isFinal: true)),
      onError: (_) {},
      onListeningEnded: () => unawaited(_restartBargeIn(responseId)),
    );
    if (!started) _bargeInActive = false;
  }

  Future<void> _restartBargeIn(String responseId) async {
    if (!_bargeInActive ||
        _bargeInInterrupted ||
        _disposed ||
        responseId != _pendingResponseId) {
      return;
    }
    _bargeInActive = false;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await _startBargeIn(responseId);
  }

  Future<void> _handleBargeIn(String value, {required bool isFinal}) async {
    if (!_bargeInActive || _disposed || value.trim().isEmpty) return;
    if (!_bargeInInterrupted &&
        isLikelyAppVoiceAssistantEcho(value, _pendingAssistantText)) {
      return;
    }
    if (!_bargeInInterrupted) {
      _bargeInInterrupted = true;
      interaction.cancelVisuals();
      _audioResponseTimeoutTimer?.cancel();
      client.sendInterrupt();
      await speech.stopPlayback();
      _pendingResponseId = null;
      phase = AppVoicePhase.listening;
      message = '我在聽，請繼續說';
    }
    transcript = value.trim();
    notifyListeners();
    if (isFinal) {
      _bargeInActive = false;
      _submittedForTurn = false;
      await _submitTranscript(transcript);
    }
  }

  Future<void> _handleAudioInterrupted(String responseId) async {
    if (responseId != _pendingResponseId) return;
    final stopping = Stopwatch()..start();
    interaction.cancelVisuals();
    _audioResponseTimeoutTimer?.cancel();
    _pendingResponseId = null;
    _bargeInEchoGate.endPlayback();
    await speech.stopPlayback();
    _recordLatency('interrupt_stop', stopping.elapsedMilliseconds);
    if (_duplexMode) {
      _serverHearing = true;
      phase = AppVoicePhase.listening;
      message = '已聽到你打斷，請繼續說';
      notifyListeners();
      return;
    }
    if (_bargeInInterrupted) return;
    _bargeInActive = false;
    await speech.stopListening();
    phase = AppVoicePhase.idle;
    notifyListeners();
    _scheduleListeningResume();
  }

  Future<void> _finishResponse(
    String responseId, {
    bool audioUnavailable = false,
  }) async {
    if (_disposed || responseId != _pendingResponseId) return;
    _audioResponseTimeoutTimer?.cancel();
    _bargeInEchoGate.endPlayback();
    if (audioUnavailable) {
      if (_duplexMode) {
        await speech.stopPlayback();
      } else {
        await speech.stopAll();
      }
    }
    _pendingResponseId = null;
    _pendingAssistantText = '';
    _bargeInActive = false;
    _bargeInInterrupted = false;
    if (audioUnavailable) {
      message = '$message（Gemini 語音暫時無法播放）';
    }
    if (_closeAfterResponse) {
      await stopAndCollapse();
      return;
    }
    phase = _duplexMode ? AppVoicePhase.listening : AppVoicePhase.idle;
    if (_duplexMode) message = '麥克風已開啟，請直接說話';
    if (_activeOperations.isNotEmpty) {
      _showWait(_activeOperations.values.last);
    } else if (_waitingForResultSpeech) {
      _showWait('資料已取得，正在等待語音整理');
      phase = AppVoicePhase.processing;
      _armFirstResponseTimeout();
    } else {
      _clearWait();
    }
    notifyListeners();
    if (!_duplexMode) _scheduleListeningResume();
  }

  String _errorMessage(String code) => switch (code) {
    'app_voice_concurrency_limit' => '目前使用人數較多，請稍後再試',
    'app_voice_rate_limit' => '今天的示範語音額度已用完',
    _ => '語音助理暫時無法使用',
  };

  Future<void> stopAndCollapse() async {
    _clearWait();
    _activeOperations.clear();
    _waitingForResultSpeech = false;
    datePlanOptions = const [];
    latency.reset();
    nextSteps = const [];
    _pendingConfirmationTaskRef = null;
    statusOnlyMode = false;
    quotaSnapshot = null;
    cooldownSnapshot = null;
    _cooldownContact = null;
    _cooldownNeedsVerify = false;
    _statusTimer?.cancel();
    _statusTimer = null;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _noticeTimer?.cancel();
    unawaited(statusSpeech.stop());
    interaction.cancelVisuals();
    _identityLoadGeneration++;
    _profileDisplayName = '';
    _profileOwnerId = null;
    _conversation.clear();
    _localAssistantPromptIds.clear();
    _tasks.clear();
    _matchTaskFingerprint = '';
    guide = null;
    permissionRepair = null;
    assistantReply = '';
    _userTranscriptId = null;
    _manualStop = true;
    expanded = false;
    _voiceModeActive = false;
    _closeAfterResponse = false;
    _pendingResponseId = null;
    _pendingConfirmationPhrase = null;
    _pendingConfirmationId = null;
    _confirmationResponseSentId = null;
    _pendingAssistantText = '';
    _bargeInActive = false;
    _bargeInInterrupted = false;
    _duplexMode = false;
    _serverHearing = false;
    _reconnecting = false;
    _reconnectAttempts = 0;
    _visibleChoiceActivationInFlight = false;
    _suppressChoiceActionsUntil = null;
    _seenResponseIds.clear();
    _playedResponseIds.clear();
    _executor?.clearVoiceSessionState();
    _bargeInEchoGate.endPlayback();
    _fallbackStopTimer?.cancel();
    _audioResponseTimeoutTimer?.cancel();
    _firstResponseTimeoutTimer?.cancel();
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _microphoneWatchdog?.cancel();
    _wakeWordRestartTimer?.cancel();
    _wakeWordListening = false;
    _lastMicrophoneFrameAt = null;
    _scriptModeActive = false;
    _scriptLinesConfig = null;
    _scriptLineActionRunning = false;
    _resumeVoicePending = false;
    await speech.stopAll();
    await client.close();
    phase = AppVoicePhase.idle;
    transcript = '';
    message = '點一下阿月，就可以開始對話';
    if (!_disposed) notifyListeners();
    if (!_disposed) _syncWakeWord();
  }

  @override
  void dispose() {
    _clearWait();
    _disposed = true;
    _statusTimer?.cancel();
    _cooldownTimer?.cancel();
    _noticeTimer?.cancel();
    unawaited(statusSpeech.stop());
    interaction.cancelVisuals();
    WidgetsBinding.instance.removeObserver(this);
    AppSession.instance.removeListener(_sessionChanged);
    preferences.removeListener(_voicePreferencesChanged);
    DeviceLocationService.instance.removeListener(_featureStatusChanged);
    PushNotificationService.instance.removeListener(_featureStatusChanged);
    AppVoiceScopeRegistry.instance.removeListener(_scopeChanged);
    AppVoiceVisibleChoiceRegistry.instance.removeListener(
      _visibleChoiceChanged,
    );
    _fallbackStopTimer?.cancel();
    _audioResponseTimeoutTimer?.cancel();
    _firstResponseTimeoutTimer?.cancel();
    _resumeListeningTimer?.cancel();
    _reconnectTimer?.cancel();
    _microphoneWatchdog?.cancel();
    _wakeWordRestartTimer?.cancel();
    unawaited(_events.cancel());
    unawaited(speech.dispose());
    unawaited(client.dispose());
    super.dispose();
  }
}
