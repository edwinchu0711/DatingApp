import 'agent_quota_service.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_session.dart';
import 'cache/app_cache.dart';
import 'image_cache_repository.dart';
import 'image_optimization_service.dart';
import 'package:appwrite/appwrite.dart';
import 'package:appwrite/enums.dart';
import 'package:appwrite/models.dart' as models;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'appwrite_config.dart';
import 'mock_auth_service.dart';
import 'profile_cache_repository.dart';

class AuthService {
  final Client _client = AppwriteConfig.getClient();
  late final Account _account;
  late final Databases _databases;
  late final Storage _storage;

  /// Mock 模式開關（測試時設置為 true）
  static bool useMock = false;

  /// In-memory profile cache. Profiles change rarely; caching avoids repeated
  /// Appwrite round-trips on every page load. Cleared on update/logout.
  static final ProfileCacheRepository _profileCache = ProfileCacheRepository();
  static Stream<ProfileUpdate> get profileUpdates => _profileCache.updates;

  AuthService({Account? account}) {
    _account = account ?? Account(_client);
    _databases = Databases(_client);
    _storage = Storage(_client);
  }

  // Initialize Appwrite (call this in main.dart before runApp)
  static Future<void> initializeAppwrite() async {
    await AppSession.instance.restore();
    AppSession.instance.addListener(() {
      if (AppSession.instance.userId == null) {
        _profileCache.clear();
        ImageCacheRepository.instance.clearMemory();
      }
    });
  }

  // Get current Appwrite user
  Future<models.User?> get currentUser async {
    final cached = AppSession.instance.user;
    if (cached != null) return models.User.fromMap(cached);
    return refreshCurrentUser();
  }

  static bool _loggingOut = false;
  static Future<void>? _logoutInFlight;
  static Future<models.User?>? _refreshing;
  Future<models.User?> refreshCurrentUser() =>
      _loggingOut || AppSession.instance.explicitlySignedOut
      ? Future.value(null)
      : _refreshing ??= _refreshCurrentUser().whenComplete(
          () => _refreshing = null,
        );

  Future<models.User?> _refreshCurrentUser() async {
    final epoch = AppSession.instance.epoch;
    try {
      final user = await _account.get().timeout(const Duration(seconds: 5));
      if (epoch != AppSession.instance.epoch) return null;
      await AppSession.instance.verified(user.toMap());
      if (!useMock) unawaited(AgentQuotaService.instance.initialize());
      return user;
    } on AppwriteException catch (e) {
      if (epoch != AppSession.instance.epoch) return null;
      if (e.code == 401 || e.code == 403) {
        await _clearAccountCache();
        return null;
      }
      AppSession.instance.connectionFailed(e);
    } catch (e) {
      if (epoch != AppSession.instance.epoch) return null;
      AppSession.instance.connectionFailed(e);
    }
    final cached = AppSession.instance.user;
    return cached == null ? null : models.User.fromMap(cached);
  }

  // Get current user (async version for compatibility)
  Future<models.User?> getCurrentUser() async {
    return await currentUser;
  }

  // Auth state - Appwrite doesn't have a stream like Firebase,
  // so we'll check session on app start
  Future<bool> get isLoggedIn async {
    if (useMock) return MockAuthService.isLoggedIn;
    return await getCurrentUser() != null;
  }

  // Email/Password Login
  Future<models.Session> login(String email, String password) async {
    final session = useMock
        ? await MockAuthService.login(email, password)
        : await _account.createEmailPasswordSession(
            email: email,
            password: password,
          );
    AppSession.instance.explicitlySignedOut = false;
    return session;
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
    if (useMock) {
      await MockAuthService.signInWithGoogle();
      AppSession.instance.explicitlySignedOut = false;
      return;
    }
    try {
      final callbackUrl = kIsWeb ? Uri.base.toString() : null;
      await _account.createOAuth2Session(
        provider: OAuthProvider.google,
        success: callbackUrl,
        failure: callbackUrl,
      );
      AppSession.instance.explicitlySignedOut = false;
      debugPrint('✅ Appwrite session 建立成功');
    } catch (e) {
      debugPrint('❌ OAuth 錯誤: $e');
      rethrow;
    }
  }

  // Logout
  Future<void> logout({Future<void>? beforeRemote}) => _logoutInFlight ??=
      _performLogout(beforeRemote).whenComplete(() => _logoutInFlight = null);

  Future<void> _performLogout(Future<void>? beforeRemote) async {
    _loggingOut = true;
    final clearing = _clearAccountCache().catchError((Object _) {});
    try {
      // Push-target removal still needs the old authenticated session.
      if (beforeRemote != null) {
        await beforeRemote
            .timeout(const Duration(seconds: 3), onTimeout: () {})
            .catchError((Object _) {});
      }
      if (useMock) {
        await MockAuthService.logout();
      } else {
        await _account
            .deleteSession(sessionId: 'current')
            .timeout(const Duration(seconds: 4));
      }
    } catch (e) {
      // Ignore if no session exists
    } finally {
      await clearing.timeout(const Duration(seconds: 1), onTimeout: () {});
      _loggingOut = false;
      if (AppSession.instance.userId == null) _profileCache.clear();
    }
  }

  Future<void> _clearAccountCache() async {
    final userId = AppSession.instance.userId;
    // Revoke synchronously before any asynchronous cleanup or remote logout.
    final clearing = AppSession.instance.signOut();
    final signedOutEpoch = AppSession.instance.epoch;
    _profileCache.clear();
    ImageCacheRepository.instance.clearMemory();
    await clearing;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (signedOutEpoch != AppSession.instance.epoch ||
            AppSession.instance.userId != null) {
          return;
        }
        if ((userId != null &&
                (key.contains(userId) &&
                    (key.startsWith('ai_rooms_cache_') ||
                        key.startsWith('chat_list_cache_') ||
                        key.startsWith('personality_chat_history_') ||
                        key.startsWith('last_ai_room_')))) ||
            key == 'ai_rooms_cache_v1:current_user' ||
            key == 'chat_list_cache_v1:current_user') {
          await prefs.remove(key);
        }
      }
    } catch (_) {}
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
  Future<models.Document> getUserProfile(
    String userId, {
    bool forceRefresh = false,
  }) => _profileCache.load(
    userId,
    forceRefresh: forceRefresh,
    fetch: () async {
      final session = AppSession.instance;
      final epoch = session.epoch;
      final owner = session.userId;
      final document = await _databases.getDocument(
        databaseId: AppwriteConfig.databaseId,
        collectionId: AppwriteConfig.collectionId,
        documentId: userId,
      );
      if (epoch != session.epoch || owner != session.userId) {
        throw StateError('Account changed');
      }
      if (userId == session.userId &&
          session.user != null &&
          !session.readOnly) {
        await session.verified(session.user!, hasProfile: true);
      }
      return document;
    },
  );

  // Update user profile
  Future<models.Document> updateUserProfile({
    required String userId,
    required Map<String, dynamic> data,
  }) async {
    AppSession.instance.requireWrite();
    final epoch = AppSession.instance.epoch;
    final owner = AppSession.instance.userId ?? userId;
    final ticket = AppCache.instance.generation(owner);
    final document = await _databases.updateDocument(
      databaseId: AppwriteConfig.databaseId,
      collectionId: AppwriteConfig.collectionId,
      documentId: userId,
      data: data,
    );
    if (epoch != AppSession.instance.epoch ||
        owner != (AppSession.instance.userId ?? userId) ||
        !AppCache.instance.isCurrent(owner, ticket)) {
      throw StateError('Account changed');
    }
    _profileCache.remember(userId, document);
    await AppCache.instance.save(
      owner,
      'profile',
      userId,
      document.toMap(),
      ticket: ticket,
    );
    await AppCache.instance.save(owner, 'profile-meta', userId, {
      'fetched_at': DateTime.now().toIso8601String(),
    }, ticket: ticket);
    if (userId == AppSession.instance.userId && !useMock) {
      unawaited(
        AgentQuotaService.instance.syncUserName().then<void>(
          (_) {},
          onError: (_, __) {},
        ),
      );
    }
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
        name: 'profile_photo.webp',
        signature: '',
        mimeType: 'image/webp',
        sizeOriginal: bytes.length,
        chunksTotal: 1,
        chunksUploaded: 1,
        $permissions: [],
      );
    }
    AppSession.instance.requireWrite();
    final optimized = await ImageOptimizationService.instance.optimize(
      bytes,
      profile: ImageOptimizationProfile.avatar,
      filename: filename,
    );
    final file = await _storage.createFile(
      bucketId: AppwriteConfig.bucketId,
      fileId: ID.unique(),
      file: InputFile.fromBytes(
        bytes: optimized.bytes,
        filename: optimized.filename,
      ),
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
        name: 'mock_photo.webp',
        signature: '',
        mimeType: 'image/webp',
        sizeOriginal: 1024,
        chunksTotal: 1,
        chunksUploaded: 1,
        $permissions: [],
      );
    }
    AppSession.instance.requireWrite();
    final source = await XFile(filePath).readAsBytes();
    final sourceName = Uri.file(filePath).pathSegments.last;
    final optimized = await ImageOptimizationService.instance.optimize(
      source,
      profile: ImageOptimizationProfile.avatar,
      filename: sourceName,
    );
    final file = await _storage.createFile(
      bucketId: AppwriteConfig.bucketId,
      fileId: ID.unique(),
      file: InputFile.fromBytes(
        bytes: optimized.bytes,
        filename: optimized.filename,
      ),
    );
    return file;
  }

  // Get profile photo URL
  String getProfilePhotoUrl(String fileId) {
    return '${AppwriteConfig.endpoint}/storage/buckets/${AppwriteConfig.bucketId}/files/$fileId/view?project=${AppwriteConfig.projectId}';
  }

  // Get profile photo bytes directly using Appwrite SDK (fixes ngrok and permission issues)
  Future<List<int>> getProfilePhotoBytes(String fileId) async {
    return ImageCacheRepository.instance.load(
      ImageCacheRepository.instance.resource(fileId),
    );
  }

  // Update user name in Appwrite Account
  Future<models.User> updateName(String name) async {
    AppSession.instance.requireWrite();
    final user = await _account.updateName(name: name);
    if (!useMock) {
      unawaited(
        AgentQuotaService.instance.syncUserName().then<void>(
          (_) {},
          onError: (_, __) {},
        ),
      );
    }
    return user;
  }

  // Update user email in Appwrite Account
  Future<models.User> updateEmail(String email, String password) async {
    AppSession.instance.requireWrite();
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
    AppSession.instance.requireWrite();
    return await _account.updatePassword(
      password: password,
      oldPassword: oldPassword,
    );
  }
}
