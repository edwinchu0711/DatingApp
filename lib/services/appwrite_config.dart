import 'package:appwrite/appwrite.dart';

class AppwriteConfig {
  // For Android emulator, use 10.0.2.2 to connect to host machine
  // For physical device, use the actual IP address of the host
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

  static Client getClient() {
    Client client = Client();
    client
        .setEndpoint(endpoint)
        .setProject(projectId)
        .setSelfSigned(status: true);
    return client;
  }
}
