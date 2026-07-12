import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'appwrite_config.dart';

class ChatMessage {
  final String id;
  final String senderId;
  final String receiverId;
  final String roomId;
  final String content;
  final DateTime timestamp;
  final bool isPending;
  final bool isFailed;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.roomId,
    required this.content,
    required this.timestamp,
    this.isPending = false,
    this.isFailed = false,
  });

  ChatMessage copyWith({
    String? id,
    String? content,
    bool? isPending,
    bool? isFailed,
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
    );
  }

  factory ChatMessage.fromApiJson(
    Map<String, dynamic> json, {
    required String currentUserId,
    required String contactId,
  }) {
    final senderId = json['sender_id']?.toString() ?? '';
    final rawTimestamp = json['timestamp'];
    final timestamp = rawTimestamp is num
        ? DateTime.fromMillisecondsSinceEpoch((rawTimestamp * 1000).round())
        : DateTime.tryParse(rawTimestamp?.toString() ?? '') ?? DateTime.now();

    return ChatMessage(
      id: json['id']?.toString() ??
          '${json['room_id']}_${senderId}_${timestamp.microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: senderId == currentUserId ? contactId : currentUserId,
      roomId: json['room_id']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      timestamp: timestamp,
    );
  }

  factory ChatMessage.local({
    required String senderId,
    required String receiverId,
    required String roomId,
    required String content,
    String? id,
  }) {
    return ChatMessage(
      id: id ?? 'local_${DateTime.now().microsecondsSinceEpoch}',
      senderId: senderId,
      receiverId: receiverId,
      roomId: roomId,
      content: content,
      timestamp: DateTime.now(),
    );
  }
}

class ChatService {
  static const String configuredBaseUrl = String.fromEnvironment(
    'MATCHMAKER_API_URL',
    defaultValue: '',
  );

  final Databases _databases = Databases(AppwriteConfig.getClient());
  final Realtime _realtime = Realtime(AppwriteConfig.getClient());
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
        queries: [
          Query.notEqual('\$id', currentUserId),
          Query.limit(50),
        ],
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
      final uri = Uri.parse('$_baseUrl/api/messages/$contactId')
          .replace(queryParameters: {'user_id': currentUserId});
      final response = await _client.get(uri).timeout(
            const Duration(seconds: 45),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to load messages (${response.statusCode})');
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final rawMessages = json['messages'];
      if (rawMessages is! List) return [];
      return rawMessages
          .whereType<Map<String, dynamic>>()
          .map(
            (item) => ChatMessage.fromApiJson(
              item,
              currentUserId: currentUserId,
              contactId: contactId,
            ),
          )
          .toList()
          .reversed
          .toList();
    } catch (e) {
      debugPrint('getMessages Error: $e');
      rethrow;
    }
  }

  Future<ChatMessage> sendMessage({
    required String senderId,
    required String receiverId,
    required String content,
  }) async {
    final roomId = getRoomId(senderId, receiverId);
    final localId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/api/direct_chat'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'user_id': senderId,
              'contact_id': receiverId,
              'message': content,
            }),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Failed to send message (${response.statusCode})');
      }
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (body['is_blocked'] == true) {
        return ChatMessage.local(
          senderId: senderId,
          receiverId: receiverId,
          roomId: roomId,
          content: content,
          id: localId,
        ).copyWith(isFailed: true);
      }
      return ChatMessage.local(
        senderId: senderId,
        receiverId: receiverId,
        roomId: roomId,
        content: content,
        id: localId,
      );
    } catch (e) {
      debugPrint('sendMessage Error: $e');
      rethrow;
    }
  }

  RealtimeSubscription subscribeToMessages() {
    return _realtime.subscribe([
      'databases.${AppwriteConfig.databaseId}.collections.${AppwriteConfig.chatCollectionId}.documents',
    ]);
  }
}
