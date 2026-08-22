import 'package:appwrite/appwrite.dart';
import 'package:appwrite/enums.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'appwrite_config.dart';
import 'mock_auth_service.dart';
class AuthService {
  final Client _client = AppwriteConfig.getClient();
  late final Account _account;
  late final Databases _databases;
  late final Storage _storage;

  /// Mock 模式開關（測試時設置為 true）
  static bool useMock = false;

  /// In-memory profile cache. Profiles change rarely; caching avoids repeated
  /// Appwrite round-trips on every page load. Cleared on update/logout.
  static final Map<String, models.Document> _profileCache = {};

  AuthService() {
    _account = Account(_client);
    _databases = Databases(_client);
    _storage = Storage(_client);
  }

  // Initialize Appwrite (call this in main.dart before runApp)
  static Future<void> initializeAppwrite() async {
    // Appwrite client is already initialized in AppwriteConfig
  }

  // Get current Appwrite user
  Future<models.User?> get currentUser async {
    try {
      return await _account.get();
    } catch (e) {
      return null;
    }
  }

  // Get current user (async version for compatibility)
  Future<models.User?> getCurrentUser() async {
    return await currentUser;
  }

  // Auth state - Appwrite doesn't have a stream like Firebase,
  // so we'll check session on app start
  Future<bool> get isLoggedIn async {
    if (useMock) return MockAuthService.isLoggedIn;
    try {
      await _account.getSession(sessionId: 'current');
      return true;
    } catch (e) {
      return false;
    }
  }

  // Email/Password Login
  Future<models.Session> login(String email, String password) async {
    if (useMock) return MockAuthService.login(email, password);
    return await _account.createEmailPasswordSession(
      email: email,
      password: password,
    );
  }

  // Email/Password Registration
  Future<models.User> register(
    String email,
    String password,
    String name,
  ) async {
    if (useMock) return MockAuthService.register(email, password, name);
    return await _account.create(
      userId: ID.unique(),
      email: email,
      password: password,
      name: name,
    );
  }

  // Google OAuth2 Sign In
  Future<void> signInWithGoogle() async {
    if (useMock) return MockAuthService.signInWithGoogle();
    try {
      final callbackUrl = kIsWeb ? Uri.base.toString() : null;
      await _account.createOAuth2Session(
        provider: OAuthProvider.google,
        success: callbackUrl,
        failure: callbackUrl,
      );
      debugPrint('✅ Appwrite session 建立成功');
    } catch (e) {
      debugPrint('❌ OAuth 錯誤: $e');
      rethrow;
    }
  }

  // Logout
  Future<void> logout() async {
    if (useMock) return MockAuthService.logout();
    try {
      await _account.deleteSession(sessionId: 'current');
    } catch (e) {
      // Ignore if no session exists
    } finally {
      _profileCache.clear();
    }
  }

  // Create user profile in Appwrite database with retry logic
  Future<models.Document?> createUserProfile({
    required String userId,
    required String name,
    required String gender,
    required String phone,
    required int age,
    required String region,
    String? photoId,
    String? interest,
  }) async {
    debugPrint('📝 AuthService.createUserProfile() called');
    debugPrint(
      '📊 Parameters: userId=$userId, name=$name, gender=$gender, age=$age, region=$region',
    );

    try {
      final data = {
        'name': name,
        'gender': gender,
        'phone': phone,
        'age': age,
        'region': region,
        'photo_id': photoId,
        if (interest != null && interest.trim().isNotEmpty)
          'interest': interest.trim(),
      };

      final document = await _databases.createDocument(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.collectionId,
        documentId: userId,
        data: data,
      );
      debugPrint('✅ Profile created successfully: ${document.$id}');
      return document;
    } on AppwriteException catch (e) {
      debugPrint('❌ AppwriteException creating profile: ${e.message}');
      debugPrint('   Code: ${e.code}, Type: ${e.type}');
      rethrow;
    } catch (e) {
      debugPrint('❌ Unexpected error creating profile: $e');
      rethrow;
    }
  }

  // Get user profile from Appwrite
  Future<models.Document> getUserProfile(String userId) async {
    final cached = _profileCache[userId];
    if (cached != null) return cached;
    final document = await _databases.getDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.collectionId,
      documentId: userId,
    );
    _profileCache[userId] = document;
    return document;
  }

  // Update user profile
  Future<models.Document> updateUserProfile({
    required String userId,
    required Map<String, dynamic> data,
  }) async {
    final document = await _databases.updateDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.collectionId,
      documentId: userId,
      data: data,
    );
    _profileCache[userId] = document;
    return document;
  }

  // Upload profile photo from bytes (used on web where there is no file path).
  Future<models.File> uploadProfilePhotoBytes(
    String userId,
    Uint8List bytes, {
    String filename = 'profile_photo.jpg',
  }) async {
    if (useMock) {
      return models.File(
        $id: 'mock-photo-id',
        $createdAt: DateTime.now().toIso8601String(),
        $updatedAt: DateTime.now().toIso8601String(),
        bucketId: AppwriteConfig.bucketId,
        name: filename,
        signature: '',
        mimeType: 'image/jpeg',
        sizeOriginal: bytes.length,
        chunksTotal: 1,
        chunksUploaded: 1,
        $permissions: [],
      );
    }
    final file = await _storage.createFile(
      bucketId: AppwriteConfig.bucketId,
      fileId: ID.unique(),
      file: InputFile.fromBytes(bytes: bytes, filename: filename),
    );
    return file;
  }

  // Upload profile photo
  Future<models.File> uploadProfilePhoto(String userId, String filePath) async {
    if (useMock) {
      // Mock 模式下返回模擬文件
      return models.File(
        $id: 'mock-photo-id',
        $createdAt: DateTime.now().toIso8601String(),
        $updatedAt: DateTime.now().toIso8601String(),
        bucketId: AppwriteConfig.bucketId,
        name: 'mock_photo.jpg',
        signature: '',
        mimeType: 'image/jpeg',
        sizeOriginal: 1024,
        chunksTotal: 1,
        chunksUploaded: 1,
        $permissions: [],
      );
    }
    final file = await _storage.createFile(
      bucketId: AppwriteConfig.bucketId,
      fileId: ID.unique(),
      file: InputFile.fromPath(path: filePath),
    );
    return file;
  }

  // Get profile photo URL
  String getProfilePhotoUrl(String fileId) {
    return '${AppwriteConfig.endpoint}/storage/buckets/${AppwriteConfig.bucketId}/files/$fileId/view?project=${AppwriteConfig.projectId}';
  }

  // Get profile photo bytes directly using Appwrite SDK (fixes ngrok and permission issues)
  Future<List<int>> getProfilePhotoBytes(String fileId) async {
    try {
      return await _storage.getFileView(
        bucketId: AppwriteConfig.bucketId,
        fileId: fileId,
      );
    } catch (e) {
      debugPrint('❌ getProfilePhotoBytes Error: $e');
      rethrow;
    }
  }

  // Update user name in Appwrite Account
  Future<models.User> updateName(String name) async {
    return await _account.updateName(name: name);
  }

  // Update user email in Appwrite Account
  Future<models.User> updateEmail(String email, String password) async {
    return await _account.updateEmail(email: email, password: password);
  }

  // Update user password
  Future<models.User> updatePassword(
    String password, {
    String? oldPassword,
  }) async {
    if (useMock) {
      final user = await MockAuthService.getCurrentUser();
      if (user != null) return user;
      throw Exception('No mock user available');
    }
    return await _account.updatePassword(
      password: password,
      oldPassword: oldPassword,
    );
  }
}
