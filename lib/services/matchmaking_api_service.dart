import 'app_session.dart';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_media.dart';

class MatchmakingApiException implements Exception {
  final String message;

  const MatchmakingApiException(this.message);

  @override
  String toString() => message;
}

class AssistantChatResponse {
  final String reply;
  final bool isLocked;
  final MediatorCardPayload? mediatorCard;

  const AssistantChatResponse({
    required this.reply,
    required this.isLocked,
    this.mediatorCard,
  });

  factory AssistantChatResponse.fromJson(Map<String, dynamic> json) {
    return AssistantChatResponse(
      reply: json['reply']?.toString() ?? '',
      isLocked: json['is_locked'] == true,
      mediatorCard: json['mediator_card'] is Map<String, dynamic>
          ? MediatorCardPayload.fromJson(
              json['mediator_card'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}

class MediatorCardPayload {
  final String text;
  final Map<String, dynamic> metadata;

  const MediatorCardPayload({required this.text, required this.metadata});

  factory MediatorCardPayload.fromJson(Map<String, dynamic> json) {
    final metadata = json['metadata'];
    return MediatorCardPayload(
      text: json['text']?.toString() ?? '',
      metadata: metadata is Map<String, dynamic> ? metadata : const {},
    );
  }
}

/// Return a bounded string from a server supplied proactive entry field.
///
/// Proactive responses are consumed by a polling UI, so an entry is treated as
/// an optional hint until it passes the same basic identity checks as a saved
/// chat message.  Keeping this boundary here means callers never need to
/// trust arbitrary fields from the response when merging it into a room.
String _safeProactiveEntryString(Object? value, {int maxLength = 512}) {
  if (value is! String) return '';
  final text = value.trim();
  if (text.isEmpty) return '';
  return text.length <= maxLength ? text : text.substring(0, maxLength);
}

double _proactiveEntryTimestamp(Object? value) {
  if (value is num) return value.toDouble();
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  return parsed == null ? 0 : parsed.millisecondsSinceEpoch / 1000;
}

/// A privacy-safe message that a global proactive response can point back to
/// in the room where the user's request started.
class ProactiveSourceEntry {
  final String roomId;
  final String messageId;
  final String content;
  final String messageType;
  final String senderId;
  final double timestamp;
  final Map<String, dynamic> metadata;

  const ProactiveSourceEntry({
    required this.roomId,
    required this.messageId,
    required this.content,
    required this.messageType,
    this.senderId = 'ai_assistant',
    this.timestamp = 0,
    this.metadata = const {},
  });

  /// Keep compatibility with code that treats API payloads as maps while the
  /// rest of the client migrates to the typed source entry.
  dynamic operator [](String key) => toMessageJson()[key];

  Map<String, dynamic> toMessageJson() => <String, dynamic>{
    'room_id': roomId,
    'message_id': messageId,
    'sender_id': senderId,
    'content': content,
    'message_type': messageType,
    'metadata': Map<String, dynamic>.from(metadata),
    'timestamp': timestamp,
  };
}

/// Normalize the optional `source_entry` returned with a global proactive
/// event into the same shape used by the room history endpoint.
///
/// The server owns the actual room membership and message id.  The client only
/// accepts the entry when both are present; the page still checks that the
/// room belongs to the currently open conversation before inserting it.
ProactiveSourceEntry? parseSafeProactiveSourceEntry(
  Object? raw, {
  String fallbackRoomId = '',
}) {
  if (raw is! Map) return null;
  final source = Map<String, dynamic>.from(raw);
  final metadataRaw = source['metadata'];
  final rawMetadata = metadataRaw is Map
      ? Map<String, dynamic>.from(metadataRaw)
      : <String, dynamic>{};

  String firstString(Iterable<Object?> values, {int maxLength = 512}) {
    for (final value in values) {
      final text = _safeProactiveEntryString(value, maxLength: maxLength);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  final roomId = firstString([
    source['room_id'],
    source['ai_room_id'],
    source['source_room_id'],
    source['origin_room_id'],
    fallbackRoomId,
  ], maxLength: 256);
  final messageId = firstString([
    source['message_id'],
    source['_id'],
    source['id'],
    source['entry_id'],
    rawMetadata['message_id'],
  ], maxLength: 256);
  final content = firstString([
    source['content'],
    source['message'],
    source['text'],
  ], maxLength: 2000);
  if (roomId.isEmpty || messageId.isEmpty || content.isEmpty) return null;

  // Only copy fields needed to render a pointer/card and navigate back to the
  // correct Hub entry.  Participant ids and arbitrary response fields never
  // become part of the room message projected to the user.
  const metadataKeys = <String>{
    'event_type',
    'proposal_room_id',
    'destination_room_id',
    'focus_match_id',
    'proposal_namespace',
    'match_id',
    'canonical_status',
    'status',
    'stage',
    'proposal_revision',
    'source_room_id',
    'source_room_title',
    'source_summary',
  };
  final metadata = <String, dynamic>{};
  for (final key in metadataKeys) {
    final value = rawMetadata[key] ?? source[key];
    if (value == null) continue;
    if (value is String) {
      final text = _safeProactiveEntryString(value, maxLength: 512);
      if (text.isNotEmpty) metadata[key] = text;
    } else if (value is num && key == 'proposal_revision') {
      metadata[key] = value.toInt();
    } else if (value is bool && key == 'canonical_status') {
      metadata[key] = value;
    }
  }
  final eventType = _safeProactiveEntryString(source['message_type']);
  final messageType = eventType == 'mediator_card' ? eventType : 'text';
  return ProactiveSourceEntry(
    roomId: roomId,
    messageId: messageId,
    senderId: 'ai_assistant',
    content: content,
    messageType: messageType,
    metadata: metadata,
    timestamp: _proactiveEntryTimestamp(
      source['timestamp'] ?? source['created_at'] ?? source['updated_at'],
    ),
  );
}

class ProactiveCheckResponse {
  final bool hasNew;
  final String message;
  final String surface;
  final String type;
  final String otherId;
  final int unreadCount;
  final String proposalRoomId;
  final String originRoomId;
  final ProactiveSourceEntry? sourceEntry;
  final Map<String, dynamic> metadata;

  const ProactiveCheckResponse({
    required this.hasNew,
    required this.message,
    this.surface = '',
    this.type = '',
    this.otherId = '',
    this.unreadCount = 0,
    this.proposalRoomId = '',
    this.originRoomId = '',
    this.sourceEntry,
    this.metadata = const {},
  });

  factory ProactiveCheckResponse.fromJson(Map<String, dynamic> json) {
    final rawMetadata = json['metadata'];
    final metadata = rawMetadata is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawMetadata)
        : <String, dynamic>{};
    metadata.putIfAbsent('event_type', () => json['type']);
    metadata.putIfAbsent('other_id', () => json['other_id']);
    if (!metadata.containsKey('matches') && json['matches'] is List) {
      metadata['matches'] = json['matches'];
    }
    final sourceRoomId = json['source_room_id']?.toString() ?? '';
    final sourceEntry = parseSafeProactiveSourceEntry(
      json['source_entry'],
      fallbackRoomId: sourceRoomId.isNotEmpty
          ? sourceRoomId
          : json['origin_room_id']?.toString() ?? '',
    );
    return ProactiveCheckResponse(
      hasNew: json['has_new'] == true,
      message: json['message']?.toString() ?? '',
      surface: json['surface']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      otherId: json['other_id']?.toString() ?? '',
      unreadCount: _intFromJson(json['unread_count']),
      proposalRoomId: json['proposal_room_id']?.toString() ?? '',
      originRoomId: json['origin_room_id']?.toString() ?? '',
      sourceEntry: sourceEntry,
      metadata: metadata,
    );
  }
}

class ApiChatMessage {
  final String id;
  final double timestamp;
  final String senderId;
  final String content;
  final String messageType;
  final Map<String, dynamic> metadata;
  final ChatMedia? media;

  const ApiChatMessage({
    this.id = '',
    this.timestamp = 0,
    required this.senderId,
    required this.content,
    this.messageType = 'text',
    this.metadata = const {},
    this.media,
  });

  factory ApiChatMessage.fromJson(Map<String, dynamic> json) {
    final metadata = json['metadata'];
    final messageType = json['message_type']?.toString() ?? 'text';
    return ApiChatMessage(
      id: (json['message_id'] ?? json['_id'] ?? json['id'])?.toString() ?? '',
      timestamp: json['timestamp'] is num
          ? (json['timestamp'] as num).toDouble()
          : (DateTime.tryParse(
                      json['timestamp']?.toString() ?? '',
                    )?.millisecondsSinceEpoch ??
                    0) /
                1000,
      senderId: json['sender_id']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      messageType: messageType,
      metadata: metadata is Map<String, dynamic> ? metadata : const {},
      media: ChatMedia.fromMessage(
        messageType: messageType,
        metadata: metadata,
      ),
    );
  }
}

class MediatorPrivateChatResponse {
  final String reply;
  final String? pendingStep;

  const MediatorPrivateChatResponse({required this.reply, this.pendingStep});

  factory MediatorPrivateChatResponse.fromJson(Map<String, dynamic> json) {
    return MediatorPrivateChatResponse(
      reply: json['reply']?.toString() ?? '',
      pendingStep: json['pending_step']?.toString(),
    );
  }
}

class RelationshipQuizQuestion {
  final String id;
  final String text;
  final List<String> options;

  const RelationshipQuizQuestion({
    required this.id,
    required this.text,
    required this.options,
  });

  factory RelationshipQuizQuestion.fromJson(Map<String, dynamic> json) {
    final options = json['options'];
    return RelationshipQuizQuestion(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      options: options is List
          ? options.map((option) => option.toString()).toList()
          : const [],
    );
  }
}

class RelationshipQuizResult {
  final int matchCount;
  final int total;
  final List<String> matchedAnswers;

  const RelationshipQuizResult({
    required this.matchCount,
    required this.total,
    required this.matchedAnswers,
  });

  factory RelationshipQuizResult.fromJson(Map<String, dynamic> json) {
    final matches = json['matches'];
    return RelationshipQuizResult(
      matchCount: _intFromJson(json['match_count']),
      total: _intFromJson(json['total']),
      matchedAnswers: matches is List
          ? matches
                .whereType<Map<String, dynamic>>()
                .map((item) => item['answer']?.toString() ?? '')
                .where((answer) => answer.isNotEmpty)
                .toList()
          : const [],
    );
  }
}

class RelationshipFunState {
  final String status;
  final List<RelationshipQuizQuestion> questions;
  final Map<String, String> myAnswers;
  final bool myCompleted;
  final bool waitingForPartner;
  final RelationshipQuizResult? result;
  final String topic;

  const RelationshipFunState({
    required this.status,
    required this.questions,
    required this.myAnswers,
    required this.myCompleted,
    required this.waitingForPartner,
    this.result,
    this.topic = '',
  });

  bool get isVisible =>
      status == 'active' || status == 'completed' || status == 'expired';

  factory RelationshipFunState.fromJson(Map<String, dynamic> json) {
    final questions = json['questions'];
    final answers = json['my_answers'];
    final result = json['result'];
    final topicBox = json['topic_box'];
    return RelationshipFunState(
      status: json['status']?.toString() ?? 'idle',
      questions: questions is List
          ? questions
                .whereType<Map<String, dynamic>>()
                .map(RelationshipQuizQuestion.fromJson)
                .where(
                  (question) =>
                      question.id.isNotEmpty && question.options.isNotEmpty,
                )
                .toList()
          : const [],
      myAnswers: answers is Map
          ? answers.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const {},
      myCompleted: json['my_completed'] == true,
      waitingForPartner: json['waiting_for_partner'] == true,
      result: result is Map<String, dynamic>
          ? RelationshipQuizResult.fromJson(result)
          : null,
      topic: topicBox is Map ? topicBox['topic']?.toString() ?? '' : '',
    );
  }
}

class PersonalityChatResponse {
  final String reply;
  final bool isComplete;
  final List<String> answerTemplates;
  final String status;
  final String? errorCode;
  final bool retryable;

  bool get hasProviderError => status == 'error' || errorCode != null;

  const PersonalityChatResponse({
    required this.reply,
    required this.isComplete,
    this.answerTemplates = const [],
    this.status = 'success',
    this.errorCode,
    this.retryable = false,
  });

  factory PersonalityChatResponse.fromJson(Map<String, dynamic> json) {
    final templates = json['answer_templates'];
    return PersonalityChatResponse(
      reply: json['reply']?.toString() ?? '',
      isComplete: json['is_complete'] == true,
      status: json['status']?.toString() ?? 'success',
      errorCode: json['error_code']?.toString(),
      retryable: json['retryable'] == true,
      answerTemplates: templates is List
          ? templates
                .map((template) => template.toString().trim())
                .where((template) => template.isNotEmpty)
                .take(2)
                .toList()
          : const [],
    );
  }
}

class GuidanceSuggestionResponse {
  final String suggestion;
  final String auditTrail;
  final String suggestionId;
  final String role;
  final double? healthScore;
  final Map<String, dynamic> raw;

  const GuidanceSuggestionResponse({
    required this.suggestion,
    required this.auditTrail,
    required this.suggestionId,
    required this.role,
    required this.healthScore,
    required this.raw,
  });

  factory GuidanceSuggestionResponse.fromJson(Map<String, dynamic> json) {
    final rawSuggestion =
        json['ui_nudge'] ??
        json['suggestion'] ??
        json['nudge'] ??
        json['message'] ??
        json['reply'] ??
        '';
    final rawHealthScore = json['health_score'];
    return GuidanceSuggestionResponse(
      suggestion: rawSuggestion.toString(),
      auditTrail: (json['audit_trail'] ?? json['audit'] ?? '').toString(),
      suggestionId: (json['suggestion_id'] ?? json['id'] ?? '').toString(),
      role: (json['role'] ?? json['current_role'] ?? '').toString(),
      healthScore: rawHealthScore is num ? rawHealthScore.toDouble() : null,
      raw: json,
    );
  }
}

class OptimizationItem {
  final String trait;
  final String reason;

  const OptimizationItem({required this.trait, required this.reason});

  factory OptimizationItem.fromJson(Map<String, dynamic> json) {
    return OptimizationItem(
      trait: json['trait']?.toString() ?? '',
      reason: json['reason']?.toString() ?? '',
    );
  }
}

class ProfileMemoryItem {
  final String label;
  final String stance;
  final String category;

  const ProfileMemoryItem({
    required this.label,
    required this.stance,
    required this.category,
  });

  factory ProfileMemoryItem.fromJson(Map<String, dynamic> json) {
    return ProfileMemoryItem(
      label: json['label']?.toString() ?? '',
      stance: json['stance']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
    );
  }
}

class MatchingAnalysis {
  final String currentContext;
  final String personalitySummary;
  final String deepProfileSummary;
  final List<OptimizationItem> optimizationItems;
  final List<ProfileMemoryItem> profileMemories;
  final bool isBigFiveComplete;
  final String proactiveFrequency;
  final bool proactiveCareEnabled;
  final bool onboardingCompleted;

  const MatchingAnalysis({
    required this.currentContext,
    required this.personalitySummary,
    required this.deepProfileSummary,
    required this.optimizationItems,
    this.profileMemories = const [],
    required this.isBigFiveComplete,
    required this.proactiveFrequency,
    this.proactiveCareEnabled = true,
    this.onboardingCompleted = false,
  });

  factory MatchingAnalysis.fromJson(Map<String, dynamic> json) {
    final items = json['optimization_items'];
    final memories = json['profile_memories'];
    final deepSummary = json['my_deep_summary']?.toString() ?? '';
    final legacyFrequency = json['proactive_frequency']?.toString() ?? 'none';
    final rawCareEnabled = json['proactive_care_enabled'];
    final careEnabled = rawCareEnabled is bool
        ? rawCareEnabled
        : !json.containsKey('proactive_frequency')
        ? true
        : {
            '60',
            '3600',
            '86400',
            'high',
            'normal',
            'low',
            'on',
            'true',
            '1',
          }.contains(legacyFrequency.toLowerCase());
    return MatchingAnalysis(
      currentContext: json['my_context']?.toString() ?? '尚無近期情境資料',
      personalitySummary: json['my_bf_summary']?.toString() ?? '尚無性格分析資料',
      deepProfileSummary: deepSummary,
      optimizationItems: items is List
          ? items
                .whereType<Map<String, dynamic>>()
                .map(OptimizationItem.fromJson)
                .toList()
          : const [],
      profileMemories: memories is List
          ? memories
                .whereType<Map<String, dynamic>>()
                .map(ProfileMemoryItem.fromJson)
                .where((memory) => memory.label.trim().isNotEmpty)
                .toList()
          : const [],
      isBigFiveComplete: json['is_complete'] == true,
      proactiveFrequency: legacyFrequency,
      proactiveCareEnabled: careEnabled,
      onboardingCompleted: json['onboarding_completed'] == true,
    );
  }
}

class MatchCandidate {
  final String matchId;
  final String userId;
  final String displayName;
  final String contrastLabel;
  final String recommendationReason;
  final List<String> distinctiveTags;

  const MatchCandidate({
    required this.matchId,
    required this.userId,
    this.displayName = '',
    required this.contrastLabel,
    required this.recommendationReason,
    required this.distinctiveTags,
  });

  MatchCandidate copyWith({String? displayName}) {
    return MatchCandidate(
      matchId: matchId,
      userId: userId,
      displayName: displayName ?? this.displayName,
      contrastLabel: contrastLabel,
      recommendationReason: recommendationReason,
      distinctiveTags: distinctiveTags,
    );
  }

  factory MatchCandidate.fromJson(Map<String, dynamic> json) {
    final tags = json['distinctive_tags'];
    return MatchCandidate(
      matchId: json['match_id']?.toString() ?? '',
      userId: json['matched_user_id']?.toString() ?? '',
      displayName:
          json['matched_user_name']?.toString() ??
          json['display_name']?.toString() ??
          '',
      contrastLabel: json['contrast_label']?.toString() ?? '',
      recommendationReason: json['recommendation_reason']?.toString() ?? '',
      distinctiveTags: tags is List
          ? tags.map((tag) => tag.toString()).toList()
          : const [],
    );
  }
}

class MatchContact {
  final String id;
  final String name;
  final String role;
  final String context;
  final bool isLocked;
  final int mediatorUnreadCount;
  final String latestMessage;
  final bool unread;
  final int unreadCount;
  final bool? nameAvailable;

  const MatchContact({
    required this.id,
    required this.name,
    required this.role,
    required this.context,
    required this.isLocked,
    this.mediatorUnreadCount = 0,
    this.latestMessage = '',
    this.unread = false,
    this.unreadCount = 0,
    this.nameAvailable,
  });

  factory MatchContact.fromJson(Map<String, dynamic> json) {
    return MatchContact(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      nameAvailable: json['name_available'] is bool
          ? json['name_available'] as bool
          : null,
      role: json['role']?.toString() ?? '',
      context: json['context']?.toString() ?? '',
      isLocked: json['is_locked'] == true,
      mediatorUnreadCount: _intFromJson(
        json['mediator_unread_count'] ?? json['private_unread_count'],
      ),
      latestMessage: json['latest_message']?.toString() ?? '',
      unread: json['unread'] == true || _intFromJson(json['unread_count']) > 0,
      unreadCount: _intFromJson(json['unread_count']),
    );
  }
}

class MatchActionResponse {
  final String status;
  final String newStatus;
  final String otherId;
  final String otherName;

  const MatchActionResponse({
    required this.status,
    required this.newStatus,
    this.otherId = '',
    this.otherName = '',
  });

  bool get isAccepted => newStatus == 'accepted';

  factory MatchActionResponse.fromJson(Map<String, dynamic> json) {
    return MatchActionResponse(
      status: json['status']?.toString() ?? '',
      newStatus: json['new_status']?.toString() ?? '',
      otherId: json['other_id']?.toString() ?? '',
      otherName: json['other_name']?.toString() ?? '',
    );
  }
}

class MatchInvitation {
  final String matchId;
  final String fromUserId;
  final String fromUserName;
  final String reason;
  final String receiverReason;
  final String context;
  final String bigFiveSummary;
  final List<String> distinctiveTags;

  const MatchInvitation({
    required this.matchId,
    required this.fromUserId,
    this.fromUserName = '',
    required this.reason,
    required this.receiverReason,
    required this.context,
    required this.bigFiveSummary,
    required this.distinctiveTags,
  });

  factory MatchInvitation.fromJson(Map<String, dynamic> json) {
    final bigFive = json['from_user_big_five'];
    final tags = json['from_user_distinctive_tags'];
    return MatchInvitation(
      matchId: json['match_id']?.toString() ?? '',
      fromUserId: json['from_user']?.toString() ?? '',
      fromUserName:
          json['from_user_name']?.toString() ??
          json['from_user_display_name']?.toString() ??
          '',
      reason: json['reason']?.toString() ?? '',
      receiverReason: json['receiver_reason']?.toString() ?? '',
      context: json['from_user_context']?.toString() ?? '',
      bigFiveSummary: bigFive is Map<String, dynamic>
          ? bigFive['summary']?.toString() ?? ''
          : '',
      distinctiveTags: tags is List
          ? tags.map((tag) => tag.toString()).toList()
          : const [],
    );
  }
}

class MatchmakingApiService {
  static const String configuredBaseUrl = String.fromEnvironment(
    'MATCHMAKER_API_URL',
    defaultValue: '',
  );

  final String baseUrl;
  final http.Client _client;

  MatchmakingApiService({String? baseUrl, http.Client? client})
    : baseUrl = (baseUrl ?? _defaultBaseUrl).replaceFirst(RegExp(r'/$'), ''),
      _client = client ?? SessionHttpClient();

  static String get _defaultBaseUrl {
    if (configuredBaseUrl.isNotEmpty) return configuredBaseUrl;
    return 'https://service.misproject.us.ci';
  }

  Future<AssistantChatResponse> sendAssistantMessage({
    required String userId,
    required String message,
  }) async {
    final json = await _post('/api/direct_chat', {
      'user_id': userId,
      'contact_id': 'ai_assistant',
      'message': message,
    });
    return AssistantChatResponse.fromJson(json);
  }

  Future<List<ApiChatMessage>> getAssistantMessages(String userId) {
    return _getMessages('/api/messages/ai_assistant', userId);
  }

  Future<List<ApiChatMessage>> getMediatorPrivateMessages({
    required String userId,
    required String otherId,
  }) {
    return _getMessages('/api/mediator/private/$otherId', userId);
  }

  Future<MediatorPrivateChatResponse> sendMediatorPrivateMessage({
    required String userId,
    required String otherId,
    required String message,
  }) async {
    final json = await _post('/api/mediator/private', {
      'user_id': userId,
      'other_id': otherId,
      'message': message,
    });
    return MediatorPrivateChatResponse.fromJson(json);
  }

  Future<int> clearMediatorPrivateMessages({
    required String userId,
    required String otherId,
  }) async {
    final json = await _delete('/api/mediator/private/$otherId', {
      'user_id': userId,
    });
    return _intFromJson(json['deleted']);
  }

  Future<RelationshipFunState> getRelationshipFunState({
    required String userId,
    required String otherId,
  }) async {
    final json = await _get('/api/relationship/fun/$otherId', {
      'user_id': userId,
    });
    return RelationshipFunState.fromJson(json);
  }

  Future<RelationshipFunState> startRelationshipQuiz({
    required String userId,
    required String otherId,
  }) async {
    final json = await _post('/api/relationship/quiz/start', {
      'user_id': userId,
      'other_id': otherId,
    });
    return RelationshipFunState.fromJson(json);
  }

  Future<RelationshipFunState> answerRelationshipQuiz({
    required String userId,
    required String otherId,
    required Map<String, String> answers,
  }) async {
    final json = await _post('/api/relationship/quiz/answer', {
      'user_id': userId,
      'other_id': otherId,
      'answers': answers,
    });
    return RelationshipFunState.fromJson(json);
  }

  Future<RelationshipFunState> cancelRelationshipQuiz({
    required String userId,
    required String otherId,
  }) async {
    final json = await _post('/api/relationship/quiz/cancel', {
      'user_id': userId,
      'other_id': otherId,
    });
    return RelationshipFunState.fromJson(json);
  }

  Future<ProactiveCheckResponse> proactiveCheck(String userId) async {
    final json = await _get('/api/proactive_check', {'user_id': userId});
    return ProactiveCheckResponse.fromJson(json);
  }

  Future<PersonalityChatResponse> sendPersonalityMessage({
    required String userId,
    required String message,
    String? initialInterest,
    String state = 'big_five',
    bool initialize = false,
    String? clientMessageId,
  }) async {
    final json = await _post('/api/chat', {
      'user_id': userId,
      'message': message,
      'state': state,
      if (initialize) 'initialize': true,
      'client_message_id': ?clientMessageId,
      if (initialInterest != null && initialInterest.trim().isNotEmpty)
        'initial_interest': initialInterest.trim(),
    }, timeout: const Duration(seconds: 65));
    return PersonalityChatResponse.fromJson(json);
  }

  Future<void> initializeBigFiveProfile({
    required String userId,
    String? initialInterest,
  }) async {
    await _post('/api/chat', {
      'user_id': userId,
      'message': '',
      'state': 'big_five',
      'initialize': true,
      if (initialInterest != null && initialInterest.trim().isNotEmpty)
        'initial_interest': initialInterest.trim(),
    });
  }

  Future<List<ApiChatMessage>> getPersonalityMessages(
    String userId, {
    String state = 'big_five',
  }) {
    return _getMessages('/api/chat/messages/$state', userId);
  }

  Future<MatchingAnalysis> getMatchingAnalysis(String userId) async {
    final json = await _get('/api/init', {'user_id': userId});
    return MatchingAnalysis.fromJson(json);
  }

  Future<GuidanceSuggestionResponse> getGuidanceSuggestion({
    required String userId,
    required String contactId,
    required String inputText,
  }) async {
    final json = await _post('/api/guidance/suggestion', {
      'user_id': userId,
      'contact_id': contactId,
      'input_text': inputText,
    });
    return GuidanceSuggestionResponse.fromJson(json);
  }

  Future<void> reportGuidanceActivity({
    required String userId,
    required String contactId,
  }) async {
    await _post('/api/guidance/activity', {
      'user_id': userId,
      'contact_id': contactId,
    });
  }

  Future<Map<String, dynamic>> getGuidanceStatus({
    required String userId,
    required String contactId,
  }) {
    return _get('/api/guidance/status', {
      'user_id': userId,
      'contact_id': contactId,
    });
  }

  Future<bool> isBigFiveComplete(String userId) async {
    final analysis = await getMatchingAnalysis(userId);
    return analysis.isBigFiveComplete;
  }

  Future<List<MatchContact>> getContacts(String userId) async {
    final json = await _get('/api/contacts', {'user_id': userId});
    final rawContacts = json['contacts'];
    if (rawContacts is! List) {
      throw const MatchmakingApiException('聯絡人清單格式錯誤。');
    }
    return rawContacts
        .whereType<Map<String, dynamic>>()
        .map(MatchContact.fromJson)
        .where((contact) => contact.id.isNotEmpty)
        .toList();
  }

  /// Lightweight polling keeps the contacts response shape for compatibility
  /// with servers that still return the full list when ignoring unread_for.
  Future<int> getMediatorUnreadCount(String userId, String contactId) async {
    final json = await _get('/api/contacts', {
      'user_id': userId,
      'unread_for': contactId,
    });
    final rawContacts = json['contacts'];
    if (rawContacts is! List) {
      throw const MatchmakingApiException('未讀狀態格式錯誤。');
    }
    for (final contact in rawContacts.whereType<Map>()) {
      if (contact['id']?.toString() == contactId) {
        final count = _intFromJson(contact['mediator_unread_count']);
        return count < 0 ? 0 : count;
      }
    }
    return 0;
  }

  Future<List<MatchInvitation>> getNotifications(String userId) async {
    final json = await _get('/api/notifications', {'user_id': userId});
    final rawNotifications = json['notifications'];
    if (rawNotifications is! List) {
      throw const MatchmakingApiException('邀請通知格式錯誤。');
    }
    return rawNotifications
        .whereType<Map<String, dynamic>>()
        .map(MatchInvitation.fromJson)
        .where((invitation) => invitation.matchId.isNotEmpty)
        .toList();
  }

  Future<void> updateSettings({
    required String userId,
    bool? proactiveCareEnabled,
    String? proactiveFrequency,
  }) async {
    final body = <String, dynamic>{'user_id': userId};
    if (proactiveCareEnabled != null) {
      body['proactive_care_enabled'] = proactiveCareEnabled;
    }
    if (proactiveFrequency != null) {
      body['proactive_frequency'] = proactiveFrequency;
    }
    await _post('/api/settings', body);
  }

  Future<void> completeOnboarding(String userId) async {
    await _post('/api/onboarding/complete', {'user_id': userId});
  }

  Future<List<MatchCandidate>> requestMatches(String userId) async {
    final json = await _post('/api/match', {
      'user_id': userId,
    }, timeout: const Duration(minutes: 2));
    final rawMatches = json['matches'];
    if (rawMatches is! List) {
      throw const MatchmakingApiException('配對結果格式錯誤。');
    }
    return rawMatches
        .whereType<Map<String, dynamic>>()
        .map(MatchCandidate.fromJson)
        .where((candidate) => candidate.matchId.isNotEmpty)
        .toList();
  }

  Future<MatchActionResponse> acceptMatch({
    required String userId,
    required String matchId,
  }) async {
    final json = await _post('/api/match/accept', {
      'user_id': userId,
      'match_id': matchId,
    });
    return MatchActionResponse.fromJson(json);
  }

  Future<void> declineMatch({
    required String userId,
    required String matchId,
    List<String> explicitReasons = const [],
  }) async {
    await _post('/api/match/decline', {
      'user_id': userId,
      'match_id': matchId,
      'explicit_reasons': explicitReasons,
    });
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      final json = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MatchmakingApiException(
          json['detail']?.toString() ?? '後端請求失敗 (${response.statusCode})。',
        );
      }
      return json;
    } on MatchmakingApiException {
      rethrow;
    } catch (e) {
      throw MatchmakingApiException('無法連線至 Match Maker 後端：$e');
    }
  }

  Future<List<ApiChatMessage>> _getMessages(String path, String userId) async {
    final json = await _get(path, {'user_id': userId});
    final messages = json['messages'];
    if (messages is! List) {
      throw const MatchmakingApiException('聊天紀錄格式錯誤。');
    }
    return messages
        .whereType<Map<String, dynamic>>()
        .map(ApiChatMessage.fromJson)
        .where((message) => message.content.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> parameters,
  ) async {
    try {
      final uri = Uri.parse(
        '$baseUrl$path',
      ).replace(queryParameters: parameters);
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 45));
      final json = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MatchmakingApiException(
          json['detail']?.toString() ?? '後端請求失敗 (${response.statusCode})。',
        );
      }
      return json;
    } on MatchmakingApiException {
      rethrow;
    } catch (e) {
      throw MatchmakingApiException('無法連線至 Match Maker 後端：$e');
    }
  }

  Future<Map<String, dynamic>> _delete(
    String path,
    Map<String, String> parameters,
  ) async {
    try {
      final uri = Uri.parse(
        '$baseUrl$path',
      ).replace(queryParameters: parameters);
      final response = await _client
          .delete(uri)
          .timeout(const Duration(seconds: 45));
      final json = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MatchmakingApiException(
          json['detail']?.toString() ?? '後端請求失敗 (${response.statusCode})。',
        );
      }
      return json;
    } on MatchmakingApiException {
      rethrow;
    } catch (e) {
      throw MatchmakingApiException('無法連線至 Match Maker 後端：$e');
    }
  }

  void dispose() {
    _client.close();
  }
}

int _intFromJson(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
