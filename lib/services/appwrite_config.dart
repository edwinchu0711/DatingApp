import 'package:appwrite/appwrite.dart';
import 'appwrite_tls_policy.dart';

class AppwriteConfig {
  // Production endpoint is unchanged. TLS exceptions are debug-only, opt-in.
  static const String endpoint = 'https://appwrite.misproject.us.ci/v1';
  static const String projectId = '6a44de590010fa46afbd';
  static const String databaseId = 'dating_db';
  static const String collectionId = 'user_profiles';
  static const String chatCollectionId = 'chat_messages';

  static const String bucketId = 'profile_photos';
  static const String chatAttachmentsBucketId = '69c77a4800264a720b8a';

  static const String postsCollectionId = 'user_posts';
  static const String postsBucketId = 'post_photos';

  /// Appwrite Messaging FCM provider id (console → Messaging → Providers).
  static const String fcmProviderId = '6a81bf000036a6eaf5e0';

  /// Browser-safe Firebase Web Push certificate public key.
  /// Override with --dart-define when rotating the Firebase key pair.
  static const String firebaseWebVapidKey = String.fromEnvironment(
    'FIREBASE_WEB_VAPID_KEY',
    defaultValue:
        'BKpWhPTL46TN2q2_pxQCjHiUlYNWvB84fGKfRUsnPlpbLGp7UUUnq5gHEvISP8Cfo7PpyNOU_-fcEcI1___6Qac',
  );

  static Client getClient() {
    Client client = Client();
    client
        .setEndpoint(endpoint)
        .setProject(projectId)
        .setSelfSigned(status: allowDevelopmentSelfSigned);
    return client;
  }
}
