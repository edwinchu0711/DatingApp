import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';
import 'matchmaking_api_service.dart';

enum RegistrationStage { account, signIn, profile, analysis, complete }

class RegistrationDetails {
  final String email;
  final String name;
  final String gender;
  final String phone;
  final int age;
  final String region;
  final String interest;

  const RegistrationDetails({
    required this.email,
    required this.name,
    required this.gender,
    required this.phone,
    required this.age,
    required this.region,
    required this.interest,
  });

  Map<String, dynamic> toJson() => {
    'email': email,
    'name': name,
    'gender': gender,
    'phone': phone,
    'age': age,
    'region': region,
    'interest': interest,
  };

  factory RegistrationDetails.fromJson(Map<String, dynamic> data) =>
      RegistrationDetails(
        email: data['email'] as String,
        name: data['name'] as String,
        gender: data['gender'] as String,
        phone: data['phone'] as String,
        age: data['age'] as int,
        region: data['region'] as String,
        interest: data['interest'] as String,
      );
}

class RegistrationCheckpoint {
  final String userId;
  final RegistrationDetails details;
  final String? photoId;
  final bool profileSaved;
  final bool photoPending;

  const RegistrationCheckpoint({
    required this.userId,
    required this.details,
    this.photoId,
    this.profileSaved = false,
    this.photoPending = false,
  });

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'details': details.toJson(),
    'photoId': photoId,
    'profileSaved': profileSaved,
    'photoPending': photoPending,
  };
}

/// Contains only unfinished basic profile data. Passwords and image bytes never
/// enter this store. Removed after both the profile and first chat are ready.
class RegistrationProgressStore {
  static const key = 'unfinished_registration_v1';

  Future<RegistrationCheckpoint?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return RegistrationCheckpoint(
        userId: data['userId'] as String,
        details: RegistrationDetails.fromJson(
          Map<String, dynamic>.from(data['details'] as Map),
        ),
        photoId: data['photoId'] as String?,
        profileSaved: data['profileSaved'] == true,
        photoPending: data['photoPending'] == true,
      );
    } catch (_) {
      await prefs.remove(key);
      return null;
    }
  }

  Future<void> save(RegistrationCheckpoint checkpoint) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(checkpoint.toJson()));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

class RegistrationFlowException implements Exception {
  final String message;
  final bool needsLogin;

  const RegistrationFlowException(this.message, {this.needsLogin = false});
}

class RegistrationOutcome {
  final String userId;
  final bool photoUploadFailed;

  const RegistrationOutcome(this.userId, {this.photoUploadFailed = false});
}

/// Resumes registration after partial success, using the existing account and
/// profile APIs. Existing profiles are verified, never overwritten on retry.
class RegistrationFlow {
  final AuthService auth;
  final RegistrationProgressStore store;
  final Future<void> Function(String userId, String interest)
  initializeAnalysis;
  RegistrationCheckpoint? checkpoint;

  RegistrationFlow({
    AuthService? auth,
    RegistrationProgressStore? store,
    Future<void> Function(String userId, String interest)? initializeAnalysis,
  }) : auth = auth ?? AuthService(),
       store = store ?? RegistrationProgressStore(),
       initializeAnalysis = initializeAnalysis ?? _initializeDefaultAnalysis;

  static Future<void> _initializeDefaultAnalysis(
    String userId,
    String interest,
  ) async {
    final api = MatchmakingApiService();
    try {
      await api.initializeBigFiveProfile(
        userId: userId,
        initialInterest: interest,
      );
    } finally {
      api.dispose();
    }
  }

  Future<RegistrationCheckpoint?> restore() async =>
      checkpoint = await store.load();

  Future<RegistrationOutcome> submit({
    required RegistrationDetails details,
    required String password,
    Future<String> Function(String userId)? uploadPhoto,
    void Function(RegistrationStage)? onStage,
  }) async {
    var progress = checkpoint;
    if (progress == null) {
      onStage?.call(RegistrationStage.account);
      try {
        final user = await auth.register(details.email, password, details.name);
        progress = RegistrationCheckpoint(userId: user.$id, details: details);
        // Keep the ID in memory before touching local storage or other APIs.
        checkpoint = progress;
        await store.save(progress);
      } on AppwriteException catch (error) {
        if (error.code == 409) {
          throw const RegistrationFlowException(
            '這個 Email 已有帳號。請回到登入，登入後會接續未完成的設定。',
            needsLogin: true,
          );
        }
        rethrow;
      }
    }
    if (details.email != progress.details.email) {
      throw const RegistrationFlowException('帳號已建立，請使用原本的 Email 繼續設定。');
    }
    onStage?.call(RegistrationStage.signIn);
    var current = await auth.getCurrentUser();
    if (current == null) {
      await auth.login(progress.details.email, password);
      current = await auth.refreshCurrentUser();
    }
    if (current?.$id != progress.userId) {
      throw const RegistrationFlowException(
        '目前登入的帳號不同。請回到登入，使用建立這份資料的帳號繼續。',
        needsLogin: true,
      );
    }
    return completeProfile(
      userId: progress.userId,
      details: details,
      uploadPhoto: uploadPhoto,
      onStage: onStage,
    );
  }

  Future<RegistrationOutcome> completeProfile({
    required String userId,
    required RegistrationDetails details,
    Future<String> Function(String userId)? uploadPhoto,
    void Function(RegistrationStage)? onStage,
    bool Function()? isCurrentUser,
  }) async {
    void checkIdentity() {
      if (isCurrentUser?.call() == false) {
        throw const RegistrationFlowException(
          '帳號狀態已變更，請重新登入繼續。',
          needsLogin: true,
        );
      }
    }

    checkIdentity();
    onStage?.call(RegistrationStage.profile);
    final previous = checkpoint?.userId == userId ? checkpoint : null;
    if (previous?.profileSaved == true) details = previous!.details;
    var photoId = previous?.photoId;
    var photoPending =
        previous?.photoPending == true ||
        (uploadPhoto != null && photoId == null);
    checkpoint = RegistrationCheckpoint(
      userId: userId,
      details: details,
      photoId: photoId,
      profileSaved: previous?.profileSaved == true,
      photoPending: photoPending,
    );
    await store.save(checkpoint!);
    var profileExists = false;
    try {
      await auth.getUserProfile(userId, forceRefresh: true);
      profileExists = true;
    } on AppwriteException catch (error) {
      if (error.code != 404 && error.type != 'document_not_found') rethrow;
    }
    checkIdentity();
    var photoUploadFailed = photoPending;
    if (!profileExists) {
      if (photoId == null && uploadPhoto != null) {
        try {
          photoId = await uploadPhoto(userId);
          photoPending = false;
          photoUploadFailed = false;
          checkpoint = RegistrationCheckpoint(
            userId: userId,
            details: details,
            photoId: photoId,
            photoPending: false,
          );
          await store.save(checkpoint!);
        } catch (_) {
          photoUploadFailed = true;
        }
      }
      checkIdentity();
      try {
        await auth.createUserProfile(
          userId: userId,
          name: details.name,
          gender: details.gender,
          phone: details.phone,
          age: details.age,
          region: details.region,
          interest: details.interest,
          photoId: photoId,
        );
      } on AppwriteException catch (error) {
        if (error.code != 409) rethrow;
        // A prior request may have succeeded after its response was lost.
        await auth.getUserProfile(userId, forceRefresh: true);
      }
    }
    checkIdentity();
    checkpoint = RegistrationCheckpoint(
      userId: userId,
      details: details,
      photoId: photoId,
      profileSaved: true,
      photoPending: photoPending,
    );
    await store.save(checkpoint!);
    // A new account's analysis may be unavailable until this call succeeds.
    // Keep the checkpoint when it fails; a retry verifies the existing profile
    // and only repeats this preparation instead of creating another account.
    onStage?.call(RegistrationStage.analysis);
    checkIdentity();
    await initializeAnalysis(userId, details.interest);
    checkIdentity();
    await store.clear();
    checkpoint = null;
    onStage?.call(RegistrationStage.complete);
    return RegistrationOutcome(userId, photoUploadFailed: photoUploadFailed);
  }
}
