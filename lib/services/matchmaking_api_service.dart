import 'dart:convert';

import 'package:http/http.dart' as http;

class MatchmakingApiException implements Exception {
  final String message;

  const MatchmakingApiException(this.message);

  @override
  String toString() => message;
}

class AssistantChatResponse {
  final String reply;
  final bool isLocked;

  const AssistantChatResponse({required this.reply, required this.isLocked});

  factory AssistantChatResponse.fromJson(Map<String, dynamic> json) {
    return AssistantChatResponse(
      reply: json['reply']?.toString() ?? '',
      isLocked: json['is_locked'] == true,
    );
  }
}

class ProactiveCheckResponse {
  final bool hasNew;
  final String message;

  const ProactiveCheckResponse({required this.hasNew, required this.message});

  factory ProactiveCheckResponse.fromJson(Map<String, dynamic> json) {
    return ProactiveCheckResponse(
      hasNew: json['has_new'] == true,
      message: json['message']?.toString() ?? '',
    );
  }
}

class ApiChatMessage {
  final String senderId;
  final String content;

  const ApiChatMessage({required this.senderId, required this.content});

  factory ApiChatMessage.fromJson(Map<String, dynamic> json) {
    return ApiChatMessage(
      senderId: json['sender_id']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
    );
  }
}

class PersonalityChatResponse {
  final String reply;
  final bool isComplete;

  const PersonalityChatResponse({
    required this.reply,
    required this.isComplete,
  });

  factory PersonalityChatResponse.fromJson(Map<String, dynamic> json) {
    return PersonalityChatResponse(
      reply: json['reply']?.toString() ?? '',
      isComplete: json['is_complete'] == true,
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

class MatchingAnalysis {
  final String currentContext;
  final String personalitySummary;
  final String deepProfileSummary;
  final List<OptimizationItem> optimizationItems;
  final bool isBigFiveComplete;
  final String proactiveFrequency;

  const MatchingAnalysis({
    required this.currentContext,
    required this.personalitySummary,
    required this.deepProfileSummary,
    required this.optimizationItems,
    required this.isBigFiveComplete,
    required this.proactiveFrequency,
  });

  factory MatchingAnalysis.fromJson(Map<String, dynamic> json) {
    final items = json['optimization_items'];
    final deepSummary = json['my_deep_summary']?.toString() ?? '';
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
      isBigFiveComplete: json['is_complete'] == true,
      proactiveFrequency: json['proactive_frequency']?.toString() ?? 'none',
    );
  }
}

class MatchCandidate {
  final String matchId;
  final String userId;
  final String contrastLabel;
  final String recommendationReason;
  final List<String> distinctiveTags;

  const MatchCandidate({
    required this.matchId,
    required this.userId,
    required this.contrastLabel,
    required this.recommendationReason,
    required this.distinctiveTags,
  });

  factory MatchCandidate.fromJson(Map<String, dynamic> json) {
    final tags = json['distinctive_tags'];
    return MatchCandidate(
      matchId: json['match_id']?.toString() ?? '',
      userId: json['matched_user_id']?.toString() ?? '',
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

  const MatchContact({
    required this.id,
    required this.name,
    required this.role,
    required this.context,
    required this.isLocked,
  });

  factory MatchContact.fromJson(Map<String, dynamic> json) {
    return MatchContact(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      context: json['context']?.toString() ?? '',
      isLocked: json['is_locked'] == true,
    );
  }
}

class MatchInvitation {
  final String matchId;
  final String fromUserId;
  final String reason;
  final String receiverReason;
  final String context;
  final String bigFiveSummary;
  final List<String> distinctiveTags;

  const MatchInvitation({
    required this.matchId,
    required this.fromUserId,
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
      _client = client ?? http.Client();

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

  Future<ProactiveCheckResponse> proactiveCheck(String userId) async {
    final json = await _get('/api/proactive_check', {'user_id': userId});
    return ProactiveCheckResponse.fromJson(json);
  }

  Future<PersonalityChatResponse> sendPersonalityMessage({
    required String userId,
    required String message,
    String? initialInterest,
    String state = 'big_five',
  }) async {
    final json = await _post('/api/chat', {
      'user_id': userId,
      'message': message,
      'state': state,
      if (initialInterest != null && initialInterest.trim().isNotEmpty)
        'initial_interest': initialInterest.trim(),
    });
    return PersonalityChatResponse.fromJson(json);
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
    required String proactiveFrequency,
  }) async {
    await _post('/api/settings', {
      'user_id': userId,
      'proactive_frequency': proactiveFrequency,
    });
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

  Future<void> acceptMatch({
    required String userId,
    required String matchId,
  }) async {
    await _post('/api/match/accept', {'user_id': userId, 'match_id': matchId});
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

  void dispose() {
    _client.close();
  }
}
