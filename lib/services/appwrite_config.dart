import 'package:appwrite/appwrite.dart';

class AppwriteConfig {
  // For Android emulator, use 10.0.2.2 to connect to host machine
  // For physical device, use the actual IP address of the host
  static const String endpoint = 'https://appwrite.misproject.us.ci/v1';
  static const String projectId = '69bcd7ed002b81443788';
  static const String databaseId = 'dating_db';
  static const String collectionId = 'user_profiles';
  static const String chatCollectionId = 'chat_messages';

  static const String bucketId = 'profile_photos';

  static Client getClient() {
    Client client = Client();
    client
        .setEndpoint(endpoint)
        .setProject(projectId)
        .addHeader('ngrok-skip-browser-warning', 'true') // 🌟 加入這行，數值隨便填什麼都可以
        .setSelfSigned(status: true);
    return client;
  }
}
