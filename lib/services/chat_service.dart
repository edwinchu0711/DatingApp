import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;
import 'appwrite_config.dart';

class ChatMessage {
  final String id;
  final String senderId;
  final String receiverId;
  final String roomId;
  final String content;
  final DateTime timestamp;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.roomId,
    required this.content,
    required this.timestamp,
  });

  factory ChatMessage.fromDocument(models.Document doc) {
    return ChatMessage(
      id: doc.$id,
      senderId: doc.data['sender_id'],
      receiverId: doc.data['receiver_id'],
      roomId: doc.data['room_id'],
      content: doc.data['content'],
      timestamp: DateTime.parse(doc.$createdAt),
    );
  }
}

class ChatService {
  final Databases _databases = Databases(AppwriteConfig.getClient());
  final Realtime _realtime = Realtime(AppwriteConfig.getClient());

  /// Generate a unique room ID by sorting user IDs alphabetically
  String getRoomId(String currentUserId, String otherUserId) {
    final List<String> ids = [currentUserId, otherUserId];
    ids.sort();
    return '${ids[0]}_${ids[1]}';
  }

  /// Get all registered user profiles (except the current user)
  Future<List<models.Document>> getUsers(String currentUserId) async {
    try {
      final response = await _databases.listDocuments(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.collectionId,
        queries: [
          Query.notEqual('\$id', currentUserId),
          Query.limit(50), // Fetch up to 50 users for now
        ],
      );
      return response.documents;
    } catch (e) {
      print('❌ getUsers Error: $e');
      rethrow;
    }
  }

  /// Get message history for a specific room
  Future<List<ChatMessage>> getMessages(String roomId) async {
    try {
      final response = await _databases.listDocuments(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.chatCollectionId,
        queries: [
          Query.equal('room_id', roomId),
          Query.orderDesc('\$createdAt'), // Get latest messages first
          Query.limit(100),
        ],
      );
      
      return response.documents
          .map((doc) => ChatMessage.fromDocument(doc))
          .toList();
    } catch (e) {
      if (e is AppwriteException && e.code == 404) {
        // Collection or attribute might not exist yet, return empty list gracefully
        return [];
      }
      print('❌ getMessages Error: $e');
      rethrow;
    }
  }

  /// Send a new message
  Future<ChatMessage> sendMessage({
    required String senderId,
    required String receiverId,
    required String content,
  }) async {
    final roomId = getRoomId(senderId, receiverId);
    try {
      final doc = await _databases.createDocument(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.chatCollectionId,
        documentId: ID.unique(),
        data: {
          'sender_id': senderId,
          'receiver_id': receiverId,
          'room_id': roomId,
          'content': content,
        },
      );
      return ChatMessage.fromDocument(doc);
    } catch (e) {
      print('❌ sendMessage Error: $e');
      rethrow;
    }
  }

  /// Subscribe to real-time message updates
  RealtimeSubscription subscribeToMessages() {
    return _realtime.subscribe([
      'databases.${AppwriteConfig.databaseId}.collections.${AppwriteConfig.chatCollectionId}.documents'
    ]);
  }
}
