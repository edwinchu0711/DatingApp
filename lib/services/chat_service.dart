import 'app_session.dart';
import 'voice_operational_status.dart';
import 'voice_message_attempts.dart';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat_media.dart';
import 'appwrite_config.dart';
import 'image_optimization_service.dart';

/// 後端指令契約：sender / receiver intervention directive。
///
/// 由 risk_backend 的 `intervention_command` 產生，經 social server
/// `public_projection()` 整包 passthrough。前端不做語意解讀，
/// 只依旗標渲染。任何缺漏欄位都以「不顯示 / 0」為安全預設。
const Set<String> kAllowedInterventionActions = <String>{
  'dismiss',
  'leave_conversation',
  'block_user',
  'report_user',
};

class InterventionActionOption {
  final String action;
  final String label;

  const InterventionActionOption({required this.action, required this.label});

  static InterventionActionOption? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final action = map['action']?.toString().trim() ?? '';
    final label = map['label']?.toString().trim() ?? '';
    if (!kAllowedInterventionActions.contains(action) || label.isEmpty) {
      return null;
    }
    return InterventionActionOption(action: action, label: label);
  }
}

class InterventionDirective {
  final String action;
  final String? title;
  final String? body;
  final String? primaryRiskType;
  final String? mascot;
  final int cooldownSeconds;
  final bool requireAcknowledgment;
  final bool showOptions;
  final bool showFeedbackButtons;
  final bool allowReportText;
  final int displayThrottleSeconds;
  final bool sanctionExempted;
  final bool suppressed;
  final String? targetUserId;
  final List<InterventionActionOption> actionOptions;
  final Map<String, dynamic> throttled;

  const InterventionDirective({
    required this.action,
    this.title,
    this.body,
    this.primaryRiskType,
    this.mascot,
    this.cooldownSeconds = 0,
    this.requireAcknowledgment = false,
    this.showOptions = false,
    this.showFeedbackButtons = false,
    this.allowReportText = false,
    this.displayThrottleSeconds = 0,
    this.sanctionExempted = false,
    this.suppressed = false,
    this.targetUserId,
    this.actionOptions = const <InterventionActionOption>[],
    this.throttled = const <String, dynamic>{},
  });

  static InterventionDirective? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final action = map['action']?.toString() ?? '';
    if (action.isEmpty || action == 'none') return null;
    final content = map['content'] is Map
        ? Map<String, dynamic>.from(map['content'] as Map)
        : const <String, dynamic>{};
    int asInt(Object? v) {
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '') ?? 0;
    }

    bool asBool(Object? v) => v == true || v?.toString() == 'true';

    final rawTarget = map['target_user_id']?.toString().trim() ?? '';
    final actionOptions = <InterventionActionOption>[];
    final rawActions = map['action_options'];
    if (rawActions is List) {
      for (final rawAction in rawActions) {
        final parsed = InterventionActionOption.tryParse(rawAction);
        if (parsed == null) continue;
        actionOptions.add(parsed);
        if (actionOptions.length == 4) break;
      }
    }

    return InterventionDirective(
      action: action,
      title: content['title']?.toString(),
      body: content['body']?.toString(),
      primaryRiskType: content['primary_risk_type']?.toString(),
      mascot: map['mascot']?.toString(),
      cooldownSeconds: asInt(map['cooldown_seconds']),
      requireAcknowledgment: asBool(map['require_acknowledgment']),
      showOptions: asBool(map['show_options']),
      showFeedbackButtons: asBool(map['show_feedback_buttons']),
      allowReportText: asBool(map['allow_report_text']),
      displayThrottleSeconds: asInt(map['display_throttle_seconds']),
      sanctionExempted: asBool(map['sanction_exempted']),
      suppressed: action == 'suppressed',
      targetUserId: rawTarget.isEmpty ? null : rawTarget,
      actionOptions: List<InterventionActionOption>.unmodifiable(actionOptions),
      throttled: map['throttled'] is Map
          ? Map<String, dynamic>.from(map['throttled'] as Map)
          : const <String, dynamic>{},
    );
  }
}

/// 傳訊回應中 `risk_assessment` 的完整視圖（寄件方才拿得到 sender 指令）。
class SenderRiskReceipt {
  final String level;
  final String delivery;
  final String triggeredByMsgId;
  final InterventionDirective? senderDirective;
  final bool sanctionExempted;

  const SenderRiskReceipt({
    required this.level,
    required this.delivery,
    required this.triggeredByMsgId,
    this.senderDirective,
    this.sanctionExempted = false,
  });

  factory SenderRiskReceipt.fromRiskMap(
    Map<String, dynamic> risk, {
    String? currentUserId,
  }) {
    final parsedDirective = InterventionDirective.tryParse(
      risk['sender_directive'],
    );
    final senderDirective =
        parsedDirective == null ||
            currentUserId == null ||
            parsedDirective.targetUserId == null ||
            parsedDirective.targetUserId == currentUserId
        ? parsedDirective
        : null;
    return SenderRiskReceipt(
      level: risk['level']?.toString() ?? 'safe',
      delivery: risk['delivery']?.toString() ?? 'delivered',
      triggeredByMsgId: risk['triggered_by_msg_id']?.toString() ?? '',
      senderDirective: senderDirective,
      sanctionExempted: risk['sanction_exempted'] == true,
    );
  }
}

const SenderRiskReceipt kSafeRiskReceipt = SenderRiskReceipt(
  level: 'safe',
  delivery: 'delivered',
  triggeredByMsgId: '',
);

/// The role of the current viewer for one persisted blocked-message notice.
///
/// New risk directives carry explicit target user ids. Historical notices that
/// predate that contract remain [unknown] so the UI can use neutral copy rather
/// than incorrectly implying that the other person sent the blocked message.
enum BlockedNoticePerspective { sender, receiver, unknown }

class ChatMessage {
  final String id;
  final String senderId;
  final String receiverId;
  final String roomId;
  final String content;
  final DateTime timestamp;
  final bool isPending;
  final bool isFailed;
  final String riskLevel;
  final String riskDelivery;
  final String messageType;
  final Map<String, dynamic> metadata;
  final ChatMedia? media;
  final String triggeredByMsgId;
  final InterventionDirective? receiverDirective;
  final SenderRiskReceipt? senderReceipt;
  final BlockedNoticePerspective blockedNoticePerspective;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.roomId,
    required this.content,
    required this.timestamp,
    this.isPending = false,
    this.isFailed = false,
    this.riskLevel = 'safe',
    this.riskDelivery = 'delivered',
    this.messageType = 'text',
    this.metadata = const <String, dynamic>{},
    this.media,
    this.triggeredByMsgId = '',
    this.receiverDirective,
    this.senderReceipt,
    this.blockedNoticePerspective = BlockedNoticePerspective.unknown,
  });

  ChatMessage copyWith({
    String? id,
    String? content,
    bool? isPending,
    bool? isFailed,
    String? riskLevel,
    String? riskDelivery,
    String? triggeredByMsgId,
    InterventionDirective? receiverDirective,
    SenderRiskReceipt? senderReceipt,
    BlockedNoticePerspective? blockedNoticePerspective,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      senderId: senderId,
      receiverId: receiverId,
      roomId: roomId,
      content: content ?? this.content,
      timestamp: timestamp,
      isPending: isPending ?? this.isPending,
      isFailed: isFailed ?? this.isFailed,
      riskLevel: riskLevel ?? this.riskLevel,
      riskDelivery: riskDelivery ?? this.riskDelivery,
      messageType: messageType,
      metadata: metadata,
      media: media,
      triggeredByMsgId: triggeredByMsgId ?? this.triggeredByMsgId,
      receiverDirective: receiverDirective ?? this.receiverDirective,
      senderReceipt: senderReceipt ?? this.senderReceipt,
      blockedNoticePerspective:
          blockedNoticePerspective ?? this.blockedNoticePerspective,
    );
  }

  factory ChatMessage.fromApiJson(
    Map<String, dynamic> json, {
    required String currentUserId,
    required String contactId,
  }) {
    final senderId = json['sender_id']?.toString() ?? '';
    final rawTimestamp = json['timestamp'];
    final rawMetadata = json['metadata'];
    final metadata = rawMetadata is Map
        ? Map<String, dynamic>.from(rawMetadata)
        : const <String, dynamic>{};
    final risk = metadata['risk'] is Map
        ? Map<String, dynamic>.from(metadata['risk'] as Map)
        : const <String, dynamic>{};
    final timestamp = rawTimestamp is num
        ? DateTime.fromMillisecondsSinceEpoch((rawTimestamp * 1000).round())
        : DateTime.tryParse(rawTimestamp?.toString() ?? '') ?? DateTime.now();
    final messageType = json['message_type']?.toString() ?? 'text';

    return ChatMessage(
      id:
          json['message_id']?.toString() ??
          json['_id']?.toString() ??
          json['id']?.toString() ??
          '${json['room_id']}_${senderId}_${timestamp.microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: senderId == currentUserId ? contactId : currentUserId,
      roomId: json['room_id']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      timestamp: timestamp,
      riskLevel:
          risk['level']?.toString() ?? json['risk_level']?.toString() ?? 'safe',
      riskDelivery: risk['delivery']?.toString() ?? 'delivered',
      triggeredByMsgId: risk['triggered_by_msg_id']?.toString() ?? '',
      messageType: messageType,
      metadata: metadata,
      media: ChatMedia.fromMessage(
        messageType: messageType,
        metadata: rawMetadata,
      ),
      receiverDirective: _receiverDirectiveFrom(
        metadata,
        risk,
        currentUserId: currentUserId,
        senderId: senderId,
        messageType: messageType,
      ),
      blockedNoticePerspective: _blockedNoticePerspectiveFrom(
        metadata,
        risk,
        currentUserId: currentUserId,
      ),
    );
  }

  factory ChatMessage.local({
    required String senderId,
    required String receiverId,
    required String roomId,
    required String content,
    String? id,
    String riskLevel = 'safe',
    String riskDelivery = 'delivered',
    String triggeredByMsgId = '',
  }) {
    return ChatMessage(
      id: id ?? 'local_${DateTime.now().microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: receiverId,
      roomId: roomId,
      content: content,
      timestamp: DateTime.now(),
      riskLevel: riskLevel,
      riskDelivery: riskDelivery,
      triggeredByMsgId: triggeredByMsgId,
    );
  }

  factory ChatMessage.image({
    required String senderId,
    required String receiverId,
    required String roomId,
    required String fileId,
    String? id,
    String? localPath,
  }) {
    return ChatMessage(
      id: id ?? 'local_${DateTime.now().microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: receiverId,
      roomId: roomId,
      content: '',
      timestamp: DateTime.now(),
      messageType: 'image',
      metadata: <String, dynamic>{'file_id': fileId},
      media: localPath != null && localPath.isNotEmpty
          ? kIsWeb
                ? ChatMedia(uri: Uri.parse(localPath), altText: '聊天圖片')
                : ChatMedia(uri: Uri.file(localPath), altText: '聊天圖片')
          : ChatMedia.fromMessage(
              messageType: 'image',
              metadata: <String, dynamic>{'file_id': fileId},
            ),
    );
  }

  factory ChatMessage.fromRealtimeEvent(
    Map<String, dynamic> payload, {
    required String currentUserId,
    required String contactId,
  }) {
    final senderId = payload['sender_id']?.toString() ?? '';
    final rawTimestamp = payload['timestamp'];
    final rawMetadata = payload['metadata'];
    Map<String, dynamic> metadata = const <String, dynamic>{};
    if (rawMetadata is Map) {
      metadata = Map<String, dynamic>.from(rawMetadata);
    } else if (rawMetadata is String && rawMetadata.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMetadata);
        if (decoded is Map) metadata = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Ignore malformed metadata; fall back to empty.
      }
    }
    final risk = metadata['risk'] is Map
        ? Map<String, dynamic>.from(metadata['risk'] as Map)
        : const <String, dynamic>{};
    final timestamp = rawTimestamp is num
        ? DateTime.fromMillisecondsSinceEpoch((rawTimestamp * 1000).round())
        : DateTime.tryParse(rawTimestamp?.toString() ?? '') ?? DateTime.now();
    final messageType = payload['message_type']?.toString() ?? 'text';

    return ChatMessage(
      id:
          payload['\$id']?.toString() ??
          payload['message_id']?.toString() ??
          '${payload['room_id']}_${senderId}_${timestamp.microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: senderId == currentUserId ? contactId : currentUserId,
      roomId: payload['room_id']?.toString() ?? '',
      content: payload['content']?.toString() ?? '',
      timestamp: timestamp,
      riskLevel:
          risk['level']?.toString() ??
          payload['risk_level']?.toString() ??
          'safe',
      riskDelivery: risk['delivery']?.toString() ?? 'delivered',
      triggeredByMsgId: risk['triggered_by_msg_id']?.toString() ?? '',
      messageType: messageType,
      metadata: metadata,
      media: ChatMedia.fromMessage(
        messageType: messageType,
        metadata: rawMetadata,
      ),
      receiverDirective: _receiverDirectiveFrom(
        metadata,
        risk,
        currentUserId: currentUserId,
        senderId: senderId,
        messageType: messageType,
      ),
      blockedNoticePerspective: _blockedNoticePerspectiveFrom(
        metadata,
        risk,
        currentUserId: currentUserId,
      ),
    );
  }
}

BlockedNoticePerspective _blockedNoticePerspectiveFrom(
  Map<String, dynamic> metadata,
  Map<String, dynamic> risk, {
  required String currentUserId,
}) {
  if (metadata['event_type']?.toString() != 'blocked_notice') {
    return BlockedNoticePerspective.unknown;
  }
  final sender = InterventionDirective.tryParse(risk['sender_directive']);
  final receiver = InterventionDirective.tryParse(
    metadata['receiver_directive'] ?? risk['receiver_directive'],
  );
  final senderMatches = sender?.targetUserId == currentUserId;
  final receiverMatches = receiver?.targetUserId == currentUserId;
  if (senderMatches && !receiverMatches) {
    return BlockedNoticePerspective.sender;
  }
  if (receiverMatches && !senderMatches) {
    return BlockedNoticePerspective.receiver;
  }
  return BlockedNoticePerspective.unknown;
}

/// 收件方指令只出現在訊息 metadata 裡（blocked_notice 系統卡或
/// 一般訊息的 risk.receiver_directive），寄件方指令永不入庫。
InterventionDirective? _receiverDirectiveFrom(
  Map<String, dynamic> metadata,
  Map<String, dynamic> risk, {
  required String currentUserId,
  required String senderId,
  required String messageType,
}) {
  // A legacy peer message can be attributed from its sender.  A legacy system
  // notice cannot: without an explicit target it was previously rendered to
  // both participants, including the sender, whenever history was reopened.
  final allowLegacy = senderId != currentUserId && messageType != 'system';
  for (final raw in <Object?>[
    metadata['receiver_directive'],
    risk['receiver_directive'],
  ]) {
    final directive = InterventionDirective.tryParse(raw);
    if (directive == null) continue;
    final target = directive.targetUserId;
    if ((target != null && target == currentUserId) ||
        (target == null && allowLegacy)) {
      return directive;
    }
  }
  return null;
}

class VoiceChatSend {
  final ChatMessage? message;
  final ChatSendOutcome outcome;
  const VoiceChatSend(this.message, this.outcome);
}

class ChatServiceException implements Exception {
  final int statusCode;
  final String message;
  final String? code;
  final Map<String, dynamic> data;

  const ChatServiceException(
    this.statusCode,
    this.message, {
    this.code,
    this.data = const {},
  });

  @override
  String toString() => message;
}

class RiskStateSnapshot {
  final String riskLevel;
  final int remainingCooldown;
  final bool known;
  final VoiceCooldown? cooldown;

  const RiskStateSnapshot({
    required this.riskLevel,
    required this.remainingCooldown,
    this.known = true,
    this.cooldown,
  });
}

class BlockUserResult {
  final bool already;

  const BlockUserResult({required this.already});
}

class UserReportResult {
  final String reportId;
  final String reviewStatus;

  const UserReportResult({required this.reportId, required this.reviewStatus});
}

/// The cursor is supplied by the server without converting its timestamp to a
/// DateTime, preserving sub-millisecond precision and same-timestamp rows.
class ChatHistoryCursor {
  final num timestamp;
  final String id;
  const ChatHistoryCursor(this.timestamp, this.id);
}

class ChatHistoryPage {
  final List<Map<String, dynamic>> rawMessages;
  final bool hasMore;
  final ChatHistoryCursor? nextBefore;
  final bool canonicalEnvelopePresent;
  final Object? canonicalCoordination;

  ChatHistoryPage.fromJson(Map<String, dynamic> body)
    : rawMessages = (body['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((value) => Map<String, dynamic>.from(value))
          .toList(),
      hasMore = body['has_more'] == true,
      nextBefore =
          body['next_before'] is num && body['next_before_id'] is String
          ? ChatHistoryCursor(
              body['next_before'] as num,
              body['next_before_id'] as String,
            )
          : null,
      canonicalEnvelopePresent = body.containsKey('date_coordination'),
      canonicalCoordination = body['date_coordination'];

  List<ChatMessage> project(
    String owner,
    String contact, {
    List<Map<String, dynamic>>? rows,
  }) {
    final projected =
        projectRelationshipDateHistory(
              rows ?? rawMessages,
              canonicalEnvelopePresent: canonicalEnvelopePresent,
              canonicalCoordination: canonicalCoordination,
            )
            .map(
              (row) => ChatMessage.fromApiJson(
                row,
                currentUserId: owner,
                contactId: contact,
              ),
            )
            .toList();
    // Preserve server ordering for timestamp ties, including sub-millisecond
    // timestamps that DateTime display conversion rounds to the same value.
    final indexed = projected.asMap().entries.toList()
      ..sort((left, right) {
        final time = right.value.timestamp.compareTo(left.value.timestamp);
        return time != 0 ? time : right.key.compareTo(left.key);
      });
    return indexed.map((entry) => entry.value).toList();
  }
}

class ChatService {
  static const String configuredBaseUrl = String.fromEnvironment(
    'MATCHMAKER_API_URL',
    defaultValue: '',
  );

  late final Databases _databases = Databases(AppwriteConfig.getClient());
  late final Realtime _realtime = Realtime(AppwriteConfig.getClient());
  final http.Client _client;
  final VoiceStatusApi _voiceStatus;

  ChatService({http.Client? client, VoiceStatusApi? statusApi})
    : _client = client ?? SessionHttpClient(),
      _voiceStatus = statusApi ?? VoiceStatusApi.instance;

  static String get _baseUrl {
    if (configuredBaseUrl.isNotEmpty) {
      return configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
    }
    return 'https://service.misproject.us.ci';
  }

  static Map<String, dynamic> _decodeResponseMap(http.Response response) {
    if (response.bodyBytes.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  static Never _throwResponseError(
    http.Response response,
    String fallbackMessage,
  ) {
    final body = _decodeResponseMap(response);
    final structured = statusMap(body['detail']);
    final detail = (structured['message'] ?? body['detail'])?.toString().trim();
    throw ChatServiceException(
      response.statusCode,
      detail == null || detail.isEmpty ? fallbackMessage : detail,
      code: structured['code']?.toString(),
      data: structured,
    );
  }

  String getRoomId(String currentUserId, String otherUserId) {
    final ids = [currentUserId, otherUserId]..sort();
    return '${ids[0]}_${ids[1]}';
  }

  Future<List<models.Document>> getUsers(String currentUserId) async {
    try {
      final response = await _databases.listDocuments(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.collectionId,
        queries: [Query.notEqual('\$id', currentUserId), Query.limit(50)],
      );
      return response.documents;
    } catch (e) {
      debugPrint('getUsers Error: $e');
      rethrow;
    }
  }

  Future<List<ChatMessage>> getMessages({
    required String currentUserId,
    required String contactId,
  }) async => (await getMessagesPage(
    currentUserId: currentUserId,
    contactId: contactId,
    limit: null,
  )).project(currentUserId, contactId);

  Future<int> clearMessages({
    required String currentUserId,
    required String contactId,
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/api/messages/$contactId',
      ).replace(queryParameters: {'user_id': currentUserId});
      final response = await _client
          .delete(uri)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _throwResponseError(response, 'Failed to clear messages');
      }
      final body = _decodeResponseMap(response);
      return body['deleted'] is int
          ? body['deleted'] as int
          : int.tryParse('${body['deleted']}') ?? 0;
    } catch (e) {
      debugPrint('clearMessages Error: $e');
      rethrow;
    }
  }

  Future<ChatHistoryPage> getMessagesPage({
    required String currentUserId,
    required String contactId,
    int? limit = 50,
    ChatHistoryCursor? before,
    ChatHistoryCursor? through,
  }) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/messages/$contactId').replace(
        queryParameters: {
          'user_id': currentUserId,
          if (through == null && limit != null) 'limit': '$limit',
          if (before != null) 'before': '${before.timestamp}',
          if (before != null) 'before_id': before.id,
          if (through != null) 'through': '${through.timestamp}',
          if (through != null) 'through_id': through.id,
          // Some deployments sit behind a CDN that cached this polling GET
          // despite its dynamic risk metadata. A nonce guarantees every poll
          // observes the canonical message history.
          '_fresh': DateTime.now().microsecondsSinceEpoch.toString(),
        },
      );
      final response = await _client
          .get(uri, headers: const {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to load messages (${response.statusCode})');
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return ChatHistoryPage.fromJson(json);
    } catch (e) {
      debugPrint('getMessages Error: $e');
      rethrow;
    }
  }

  void dispose() => _client.close();

  Future<ChatMessage> sendMessage({
    required String senderId,
    required String receiverId,
    required String content,
    required String clientMessageId,
    String? fileId,
  }) async {
    final roomId = getRoomId(senderId, receiverId);
    final localId = clientMessageId;
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/api/direct_chat'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'user_id': senderId,
              'contact_id': receiverId,
              'message': content,
              'client_message_id': clientMessageId,
              if (fileId != null && fileId.isNotEmpty) 'file_id': fileId,
            }),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _throwResponseError(response, 'Failed to send message');
      }
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final rawRisk = body['risk_assessment'];
      final risk = rawRisk is Map
          ? Map<String, dynamic>.from(rawRisk)
          : const <String, dynamic>{};
      final receipt = SenderRiskReceipt.fromRiskMap(
        risk,
        currentUserId: senderId,
      );
      final riskLevel = receipt.level;
      final riskDelivery = receipt.delivery;
      final triggeredByMsgId = receipt.triggeredByMsgId;
      if (body['is_blocked'] == true) {
        final blocked = fileId != null && fileId.isNotEmpty
            ? ChatMessage.image(
                senderId: senderId,
                receiverId: receiverId,
                roomId: roomId,
                fileId: fileId,
                id: localId,
              )
            : ChatMessage.local(
                senderId: senderId,
                receiverId: receiverId,
                roomId: roomId,
                content: content,
                id: localId,
              );
        return blocked.copyWith(
          isFailed: true,
          riskLevel: riskLevel,
          riskDelivery: riskDelivery,
          triggeredByMsgId: triggeredByMsgId,
          senderReceipt: receipt,
        );
      }
      if (fileId != null && fileId.isNotEmpty) {
        return ChatMessage.image(
          senderId: senderId,
          receiverId: receiverId,
          roomId: roomId,
          fileId: fileId,
          id: localId,
        ).copyWith(
          riskLevel: riskLevel,
          riskDelivery: riskDelivery,
          triggeredByMsgId: triggeredByMsgId,
          senderReceipt: receipt,
        );
      }
      return ChatMessage.local(
        senderId: senderId,
        receiverId: receiverId,
        roomId: roomId,
        content: content,
        id: localId,
        riskLevel: riskLevel,
        riskDelivery: riskDelivery,
        triggeredByMsgId: triggeredByMsgId,
      ).copyWith(senderReceipt: receipt);
    } catch (e) {
      debugPrint('sendMessage Error: $e');
      rethrow;
    }
  }

  Future<VoiceChatSend> sendVoiceMessage({
    required String senderId,
    required String receiverId,
    required String content,
    VoiceStatusApi? statusApi,
  }) async {
    final api = statusApi ?? _voiceStatus;
    final epoch = AppSession.instance.epoch;
    final store = VoiceMessageAttempts.instance;
    final attempt = await store.prepare(senderId, receiverId, content);
    final attemptId = attempt['id'] as String;
    ChatSendOutcome result(
      String state,
      String text,
      VoiceCooldown cooldown, {
      String? code,
      String senderMessage = '',
      bool riskAvailable = false,
    }) => ChatSendOutcome(
      delivery: state,
      message:
          '$text${senderMessage.isEmpty ? '' : ' $senderMessage'} ${cooldown.summary}',
      errorCode: code,
      cooldown: cooldown,
      contactId: receiverId,
      senderMessage: senderMessage,
      riskAvailable: riskAvailable,
    );
    if (epoch != AppSession.instance.epoch) {
      await store.clearOwner(senderId);
      return VoiceChatSend(
        null,
        result(
          'not_sent',
          '登入狀態已變更，沒有傳送。',
          VoiceCooldown(const {'state': 'unknown'}),
          code: 'unauthenticated',
        ),
      );
    }
    final snapshot = await api.chat(
      receiverId,
      attemptId: attempt['state'] == 'unknown' ? attemptId : '',
    );
    final data = statusMap(snapshot['data']);
    final cooldown = VoiceCooldown(statusMap(data['cooldown']));
    final previousDelivery = statusMap(data['delivery']);
    if (epoch != AppSession.instance.epoch) {
      await store.clearOwner(senderId);
      return VoiceChatSend(
        null,
        result('not_sent', '登入狀態已變更，沒有傳送。', cooldown, code: 'unauthenticated'),
      );
    }
    if (attempt['state'] == 'unknown') {
      final state = previousDelivery['state']?.toString() ?? 'unknown';
      if (state == 'delivered' || state == 'blocked') {
        await store.save(senderId, receiverId, {
          ...attempt,
          'state': state,
          if (state == 'delivered') 'text': '',
        });
      }
      return VoiceChatSend(
        null,
        result(
          state,
          state == 'delivered'
              ? '已確認先前訊息已送出，沒有重複傳送。'
              : state == 'blocked'
              ? '已確認先前訊息內容被攔截，沒有重送。'
              : '尚無法確認先前訊息是否送出，沒有重新傳送。',
          cooldown,
          code: state == 'delivered'
              ? null
              : state == 'blocked'
              ? 'risk_blocked'
              : 'delivery_unknown',
        ),
      );
    }
    if (!cooldown.known || cooldown.active) {
      return VoiceChatSend(
        null,
        result(
          'not_sent',
          '訊息尚未送出，草稿已保留。',
          cooldown,
          code: cooldown.active
              ? 'risk_cooldown'
              : snapshot['error_code']?.toString() ?? 'risk_unavailable',
        ),
      );
    }
    // Persist uncertainty before issuing HTTP, including app termination mid-request.
    await store.save(senderId, receiverId, {...attempt, 'state': 'unknown'});
    if (epoch != AppSession.instance.epoch) {
      await store.clearOwner(senderId);
      return VoiceChatSend(
        null,
        result('not_sent', '登入狀態已變更，沒有傳送。', cooldown, code: 'unauthenticated'),
      );
    }
    try {
      final sent = await sendMessage(
        senderId: senderId,
        receiverId: receiverId,
        content: content,
        clientMessageId: attemptId,
      );
      final state = sent.riskDelivery == 'blocked' || sent.isFailed
          ? 'blocked'
          : 'delivered';
      if (epoch != AppSession.instance.epoch) {
        return VoiceChatSend(sent, result(state, '傳送結果已收到；登入狀態已變更。', cooldown));
      }
      await store.save(senderId, receiverId, {
        ...attempt,
        'state': state,
        if (state == 'delivered') 'text': '',
      });
      final latest = await api.chat(receiverId, attemptId: attemptId);
      final current = VoiceCooldown(
        statusMap(statusMap(latest['data'])['cooldown']),
      );
      final senderDirective = sent.senderReceipt?.senderDirective;
      final senderText = senderDirective?.suppressed == true
          ? ''
          : senderDirective?.body ?? '';
      return VoiceChatSend(
        sent,
        result(
          state,
          state == 'delivered' ? '訊息已送出。' : '這則訊息內容被攔截，沒有送出。',
          current,
          code: state == 'blocked' ? 'risk_blocked' : null,
          senderMessage: senderText,
          riskAvailable: sent.riskLevel != 'unavailable',
        ),
      );
    } on ChatServiceException catch (error) {
      final definite =
          const {
            'risk_cooldown',
            'risk_unavailable',
            'contact_unavailable',
            'agent_quota_exhausted',
            'agent_quota_unavailable',
          }.contains(error.code) ||
          error.statusCode == 403;
      if (definite) {
        if (epoch == AppSession.instance.epoch) {
          await store.save(senderId, receiverId, {
            ...attempt,
            'state': 'not_sent',
          });
        }
        return VoiceChatSend(
          null,
          result(
            'not_sent',
            error.message,
            VoiceCooldown(statusMap(error.data['cooldown'])),
            code: error.code ?? 'contact_unavailable',
          ),
        );
      }
    } catch (_) {
      /* Reconcile ambiguous transport failures below. */
    }
    if (epoch != AppSession.instance.epoch) {
      await store.clearOwner(senderId);
      return VoiceChatSend(
        null,
        result(
          'unknown',
          '登入狀態已變更，請回到原帳號查詢傳送結果。',
          VoiceCooldown(const {'state': 'unknown'}),
          code: 'unauthenticated',
        ),
      );
    }
    final latest = await api.chat(receiverId, attemptId: attemptId);
    final latestData = statusMap(latest['data']);
    final state =
        statusMap(latestData['delivery'])['state']?.toString() ?? 'unknown';
    if (epoch == AppSession.instance.epoch &&
        (state == 'delivered' || state == 'blocked')) {
      await store.save(senderId, receiverId, {
        ...attempt,
        'state': state,
        if (state == 'delivered') 'text': '',
      });
    }
    return VoiceChatSend(
      null,
      result(
        state,
        state == 'delivered'
            ? '已確認訊息已送出，沒有重複傳送。'
            : state == 'blocked'
            ? '訊息內容被攔截，沒有送出。'
            : '暫時無法確認是否送出，已保留草稿，請先查詢傳送結果。',
        VoiceCooldown(statusMap(latestData['cooldown'])),
        code: state == 'delivered'
            ? null
            : state == 'blocked'
            ? 'risk_blocked'
            : 'delivery_unknown',
      ),
    );
  }

  RealtimeSubscription? subscribeToMessages() {
    try {
      return _realtime.subscribe([
        'databases.${AppwriteConfig.databaseId}.collections.${AppwriteConfig.chatCollectionId}.documents',
      ]);
    } catch (e) {
      debugPrint('Realtime subscribe exception: $e');
      return null;
    }
  }

  /// Submit receiver/sender comfort feedback for one intervention.
  ///
  /// [role] is 'receiver' or 'sender'; [feedback] is 'comfortable' or
  /// 'uncomfortable'; [detail] is optional explanatory text kept for manual
  /// review and never used by the risk algorithms.
  Future<void> submitFeedback({
    required String triggeredByMsgId,
    required String role,
    required String feedback,
    String? detail,
  }) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/api/pair/risk_feedback'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'triggered_by_msg_id': triggeredByMsgId,
              'role': role,
              'feedback': feedback,
              if (detail != null && detail.trim().isNotEmpty)
                'detail': detail.trim(),
            }),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to submit feedback (${response.statusCode})');
      }
    } catch (e) {
      debugPrint('submitFeedback Error: $e');
      rethrow;
    }
  }

  Future<Map<String, String>> getReceiverFeedbackStatuses({
    required String currentUserId,
    required String contactId,
    required Iterable<String> triggeredByMessageIds,
  }) async {
    final ids = triggeredByMessageIds
        .where((value) => value.trim().isNotEmpty)
        .toSet()
        .take(50)
        .toList();
    if (ids.isEmpty) return <String, String>{};
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/pair/risk_feedback/status'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'user_id': currentUserId,
            'contact_id': contactId,
            'triggered_by_msg_ids': ids,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to load intervention feedback');
    }
    final body = _decodeResponseMap(response);
    final raw = body['feedback_by_message'];
    if (raw is! Map) return <String, String>{};
    return <String, String>{
      for (final entry in raw.entries)
        if (entry.value == 'comfortable' || entry.value == 'uncomfortable')
          entry.key.toString(): entry.value.toString(),
    };
  }

  /// Submit the protected receiver's free-form intervention report.
  ///
  /// This is intentionally separate from person reports and feedback.
  Future<void> submitReceiverReport({
    required String triggeredByMsgId,
    required String receiverId,
    required String reportText,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/pair/risk_report'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'triggered_by_msg_id': triggeredByMsgId,
            'receiver_id': receiverId,
            'report_text': reportText.trim(),
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to submit receiver report');
    }
  }

  Future<RiskStateSnapshot> getRiskState({
    required String conversationId,
    required String userId,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/pair/risk_state').replace(
      queryParameters: <String, String>{
        'conversation_id': conversationId,
        'user_id': userId,
      },
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to load risk state');
    }
    final body = _decodeResponseMap(response);
    final rawRemaining = body['remaining_cooldown'];
    final remaining = rawRemaining is num
        ? rawRemaining.toInt()
        : int.tryParse(rawRemaining?.toString() ?? '') ?? 0;
    return RiskStateSnapshot(
      riskLevel: body['risk_level']?.toString() ?? 'safe',
      remainingCooldown: remaining < 0 ? 0 : remaining,
      known: body['cooldown'] == null
          ? rawRemaining != null
          : VoiceCooldown(statusMap(body['cooldown'])).known,
      cooldown: body['cooldown'] == null
          ? null
          : VoiceCooldown(statusMap(body['cooldown'])),
    );
  }

  Future<BlockUserResult> blockUser({
    required String blockerId,
    required String blockedId,
    String? conversationId,
    String source = 'manual',
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/pair/risk_block'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'blocker_id': blockerId,
            'blocked_id': blockedId,
            if (conversationId != null && conversationId.isNotEmpty)
              'conversation_id': conversationId,
            'source': source,
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to block user');
    }
    final body = _decodeResponseMap(response);
    return BlockUserResult(already: body['already'] == true);
  }

  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/pair/risk_unblock'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'blocker_id': blockerId, 'blocked_id': blockedId}),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to unblock user');
    }
  }

  Future<List<String>> getBlockedUserIds(String userId) async {
    final uri = Uri.parse(
      '$_baseUrl/api/pair/risk_blocks',
    ).replace(queryParameters: <String, String>{'user_id': userId});
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to load blocked users');
    }
    final rawIds = _decodeResponseMap(response)['blocked_user_ids'];
    if (rawIds is! List) return const <String>[];
    return <String>[
      for (final raw in rawIds)
        if (raw.toString().trim().isNotEmpty) raw.toString(),
    ];
  }

  Future<UserReportResult> reportUser({
    required String reporterId,
    required String reportedId,
    required String reasonCategory,
    String? conversationId,
    String? detailText,
    String? triggeredByMsgId,
  }) async {
    final detail = detailText?.trim() ?? '';
    final trigger = triggeredByMsgId?.trim() ?? '';
    final response = await _client
        .post(
          Uri.parse('$_baseUrl/api/pair/risk_report_user'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'reporter_id': reporterId,
            'reported_id': reportedId,
            if (conversationId != null && conversationId.isNotEmpty)
              'conversation_id': conversationId,
            'reason_category': reasonCategory,
            if (detail.isNotEmpty) 'detail_text': detail,
            if (trigger.isNotEmpty) 'triggered_by_msg_id': trigger,
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _throwResponseError(response, 'Failed to report user');
    }
    final body = _decodeResponseMap(response);
    return UserReportResult(
      reportId: body['report_id']?.toString() ?? '',
      reviewStatus: body['review_status']?.toString() ?? 'pending',
    );
  }

  /// Submit a sender appeal for one intervention.
  ///
  /// The appeal text is kept for manual review and never affects risk scores.
  Future<void> submitAppeal({
    required String triggeredByMsgId,
    required String senderId,
    required String appealText,
  }) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/api/pair/risk_appeal'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'triggered_by_msg_id': triggeredByMsgId,
              'sender_id': senderId,
              'appeal_text': appealText.trim(),
            }),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to submit appeal (${response.statusCode})');
      }
    } catch (e) {
      debugPrint('submitAppeal Error: $e');
      rethrow;
    }
  }

  late final Storage _storage = Storage(AppwriteConfig.getClient());

  Future<String> uploadChatImage(
    Uint8List bytes, {
    String filename = 'chat_image.jpg',
  }) async {
    try {
      final optimized = await ImageOptimizationService.instance.optimize(
        bytes,
        profile: ImageOptimizationProfile.content,
        filename: filename,
      );
      final file = await _storage.createFile(
        bucketId: AppwriteConfig.chatAttachmentsBucketId,
        fileId: ID.unique(),
        file: InputFile.fromBytes(
          bytes: optimized.bytes,
          filename: optimized.filename,
        ),
      );
      return file.$id;
    } catch (e) {
      debugPrint('uploadChatImage Error: $e');
      rethrow;
    }
  }
}

const Set<String> _dateCoordinationEventTypes = <String>{
  'date_coordination_invite',
  'date_coordination_form',
  'date_coordination_success',
  'date_coordination_cancelled',
  'date_coordination_expired',
};

const Set<String> _liveDateCoordinationStatuses = <String>{
  'pending_partner',
  'active',
};

const List<String> _canonicalDateCoordinationFields = <String>[
  'coordination_id',
  'status',
  'initiator_id',
  'invitee_id',
  'revision',
  'form',
  'confirmations',
  'calendar_event_id',
];

/// Reconcile persisted date cards with the canonical coordination included in
/// the message-history envelope.
///
/// Message cards are durable history and can lag behind the match document.
/// Only the newest card for the canonical coordination is made actionable;
/// orphaned live-looking cards become an inert `expired` projection. If an old
/// server omits the envelope entirely, history is left untouched.
List<Map<String, dynamic>> projectRelationshipDateHistory(
  List<dynamic> rawMessages, {
  required bool canonicalEnvelopePresent,
  Object? canonicalCoordination,
}) {
  final messages = rawMessages
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  if (!canonicalEnvelopePresent) return messages;

  final canonical = canonicalCoordination is Map
      ? Map<String, dynamic>.from(canonicalCoordination)
      : const <String, dynamic>{};
  final canonicalId = canonical['coordination_id']?.toString() ?? '';

  int? canonicalCardIndex;
  double canonicalCardTimestamp = double.negativeInfinity;
  if (canonicalId.isNotEmpty) {
    for (var index = 0; index < messages.length; index++) {
      final item = messages[index];
      if (!_isDateCoordinationCard(item)) continue;
      final metadata = _metadataMap(item);
      if (metadata['coordination_id']?.toString() != canonicalId) continue;
      final timestamp = _timestampSortValue(item['timestamp']);
      if (canonicalCardIndex == null || timestamp >= canonicalCardTimestamp) {
        canonicalCardIndex = index;
        canonicalCardTimestamp = timestamp;
      }
    }
  }

  for (var index = 0; index < messages.length; index++) {
    final item = messages[index];
    if (!_isDateCoordinationCard(item)) continue;
    final metadata = _metadataMap(item);
    final storedStatus = metadata['status']?.toString() ?? '';

    if (index == canonicalCardIndex) {
      for (final field in _canonicalDateCoordinationFields) {
        if (canonical.containsKey(field)) metadata[field] = canonical[field];
      }
      final canonicalStatus = metadata['status']?.toString() ?? storedStatus;
      metadata['event_type'] = _dateCoordinationEventType(canonicalStatus);
      item['content'] = _dateCoordinationContent(canonicalStatus);
      item['metadata'] = metadata;
      continue;
    }

    if (_liveDateCoordinationStatuses.contains(storedStatus)) {
      metadata['status'] = 'expired';
      metadata['event_type'] = 'date_coordination_expired';
      item['content'] = _dateCoordinationContent('expired');
      item['metadata'] = metadata;
    }
  }
  return messages;
}

bool _isDateCoordinationCard(Map<String, dynamic> item) {
  if (item['message_type']?.toString() != 'mediator_card') return false;
  final eventType = _metadataMap(item)['event_type']?.toString() ?? '';
  return _dateCoordinationEventTypes.contains(eventType);
}

Map<String, dynamic> _metadataMap(Map<String, dynamic> item) {
  final raw = item['metadata'];
  return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
}

double _timestampSortValue(Object? raw) {
  if (raw is num) return raw.toDouble();
  final parsed = DateTime.tryParse(raw?.toString() ?? '');
  return parsed?.microsecondsSinceEpoch.toDouble() ?? double.negativeInfinity;
}

String _dateCoordinationEventType(String status) {
  switch (status) {
    case 'pending_partner':
      return 'date_coordination_invite';
    case 'active':
      return 'date_coordination_form';
    case 'completed':
      return 'date_coordination_success';
    case 'expired':
      return 'date_coordination_expired';
    default:
      return 'date_coordination_cancelled';
  }
}

String _dateCoordinationContent(String status) {
  switch (status) {
    case 'pending_partner':
      return '阿月收到約會提議，正在等對方決定要不要一起協調。';
    case 'active':
      return '阿月幫你們保留了一張共享約會表單；修改後請雙方重新確認。';
    case 'completed':
      return '🎉 約會已成立，已加入雙方行事曆。';
    case 'declined':
      return '這次約會協調沒有開始，先維持舒服的聊天節奏吧。';
    case 'cancelled':
      return '這次約會已取消，行事曆會保留取消紀錄。';
    case 'expired':
      return '這張約會邀請已失效，無法再接受或拒絕。';
    default:
      return '約會協調狀態已更新。';
  }
}

List<ChatMessage> reconcileChatMessages(
  List<ChatMessage> current,
  List<ChatMessage> server,
) {
  final remainingLocal = current.where((message) {
    if (!message.id.startsWith('local_')) return false;
    if (message.isFailed) {
      // A blocked attempt is represented by the durable centered system
      // notice, never by a sender-side failed speech bubble.
      return message.riskLevel != 'blocked' &&
          message.riskDelivery != 'blocked';
    }
    return !server.any(
      (remote) =>
          remote.senderId == message.senderId &&
          remote.content.trim() == message.content.trim() &&
          remote.timestamp.difference(message.timestamp).abs() <
              const Duration(minutes: 2),
    );
  });

  final merged = <ChatMessage>[...remainingLocal, ...server];
  final seenIds = <String>{};
  merged.removeWhere((message) => !seenIds.add(message.id));
  merged.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return merged;
}
