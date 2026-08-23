import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat_media.dart';
import 'appwrite_config.dart';

/// 後端指令契約：sender / receiver intervention directive。
///
/// 由 risk_backend 的 `intervention_command` 產生，經 social server
/// `public_projection()` 整包 passthrough。前端不做語意解讀，
/// 只依旗標渲染。任何缺漏欄位都以「不顯示 / 0」為安全預設。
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

  factory SenderRiskReceipt.fromRiskMap(Map<String, dynamic> risk) {
    return SenderRiskReceipt(
      level: risk['level']?.toString() ?? 'safe',
      delivery: risk['delivery']?.toString() ?? 'delivered',
      triggeredByMsgId: risk['triggered_by_msg_id']?.toString() ?? '',
      senderDirective: InterventionDirective.tryParse(risk['sender_directive']),
      sanctionExempted: risk['sanction_exempted'] == true,
    );
  }
}

const SenderRiskReceipt kSafeRiskReceipt = SenderRiskReceipt(
  level: 'safe',
  delivery: 'delivered',
  triggeredByMsgId: '',
);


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
      receiverDirective: _receiverDirectiveFrom(metadata, risk),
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
      receiverDirective: _receiverDirectiveFrom(metadata, risk),
    );
  }
}

/// 收件方指令只出現在訊息 metadata 裡（blocked_notice 系統卡或
/// 一般訊息的 risk.receiver_directive），寄件方指令永不入庫。
InterventionDirective? _receiverDirectiveFrom(
  Map<String, dynamic> metadata,
  Map<String, dynamic> risk,
) {
  return InterventionDirective.tryParse(metadata['receiver_directive']) ??
      InterventionDirective.tryParse(risk['receiver_directive']);
}

class ChatService {
  static const String configuredBaseUrl = String.fromEnvironment(
    'MATCHMAKER_API_URL',
    defaultValue: '',
  );

  late final Databases _databases = Databases(AppwriteConfig.getClient());
  late final Realtime _realtime = Realtime(AppwriteConfig.getClient());
  final http.Client _client;

  ChatService({http.Client? client}) : _client = client ?? http.Client();

  static String get _baseUrl {
    if (configuredBaseUrl.isNotEmpty) {
      return configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
    }
    return 'https://service.misproject.us.ci';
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
  }) async {
    try {
      final uri = Uri.parse(
        '$_baseUrl/api/messages/$contactId',
      ).replace(queryParameters: {'user_id': currentUserId});
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to load messages (${response.statusCode})');
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final rawMessages = json['messages'];
      if (rawMessages is! List) return [];
      final messages = rawMessages
          .whereType<Map<String, dynamic>>()
          .map(
            (item) => ChatMessage.fromApiJson(
              item,
              currentUserId: currentUserId,
              contactId: contactId,
            ),
          )
          .toList();
      messages.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return messages;
    } catch (e) {
      debugPrint('getMessages Error: $e');
      rethrow;
    }
  }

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
        throw Exception('Failed to send message (${response.statusCode})');
      }
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final rawRisk = body['risk_assessment'];
      final risk = rawRisk is Map
          ? Map<String, dynamic>.from(rawRisk)
          : const <String, dynamic>{};
      final receipt = SenderRiskReceipt.fromRiskMap(risk);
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
      final file = await _storage.createFile(
        bucketId: AppwriteConfig.chatAttachmentsBucketId,
        fileId: ID.unique(),
        file: InputFile.fromBytes(bytes: bytes, filename: filename),
      );
      return file.$id;
    } catch (e) {
      debugPrint('uploadChatImage Error: $e');
      rethrow;
    }
  }
}

List<ChatMessage> reconcileChatMessages(
  List<ChatMessage> current,
  List<ChatMessage> server,
) {
  final remainingLocal = current.where((message) {
    if (!message.id.startsWith('local_')) return false;
    if (message.isFailed) return true;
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
