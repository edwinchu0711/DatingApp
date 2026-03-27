import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart';

/// Mock AuthService for Integration Testing
/// 
/// 使用方法：
/// 1. 在測試中創建 MockAuthService
/// 2. 調用 initializeMock() 設置模擬用戶
/// 3. 使用 mainWithOverrides() 啟動 App
class MockAuthService {
  static bool _isLoggedIn = false;
  static User? _mockUser;
  static Map<String, dynamic>? _mockProfile;

  /// 初始化模擬用戶（測試前調用）
  static void initializeMock({
    bool isLoggedIn = true,
    String userId = 'test-user-id',
    String email = 'test@example.com',
    String name = '測試用戶',
  }) {
    _isLoggedIn = isLoggedIn;
    _mockUser = User(
      $id: userId,
      $createdAt: DateTime.now().toIso8601String(),
      $updatedAt: DateTime.now().toIso8601String(),
      name: name,
      registration: DateTime.now().toIso8601String(),
      status: true,
      labels: [],
      passwordUpdate: '',
      email: email,
      phone: '',
      emailVerification: true,
      phoneVerification: false,
      mfa: false,
      prefs: Preferences(data: {}),
      targets: [],
      accessedAt: DateTime.now().toIso8601String(),
    );
    _mockProfile = {
      'name': name,
      'gender': 'male',
      'phone': '0912345678',
      'age': 25,
      'region': '台北市',
      'photo_id': null,
    };
  }

  /// 清除模擬狀態
  static void resetMock() {
    _isLoggedIn = false;
    _mockUser = null;
    _mockProfile = null;
  }

  /// 模擬登入狀態
  static Future<bool> get isLoggedIn async => _isLoggedIn;

  /// 模擬當前用戶
  static Future<User?> getCurrentUser() async => _mockUser;

  /// 模擬用戶資料
  static Future<Document> getUserProfile(String userId) async {
    if (_mockProfile == null) {
      throw Exception('Profile not found');
    }
    
    return Document(
      $id: userId,
      $collectionId: 'user_profiles',
      $databaseId: 'dating_db',
      $createdAt: DateTime.now().toIso8601String(),
      $updatedAt: DateTime.now().toIso8601String(),
      $permissions: [],
      data: _mockProfile!,
    );
  }

  /// 模擬登出
  static Future<void> logout() async {
    _isLoggedIn = false;
    _mockUser = null;
    _mockProfile = null;
  }

  /// 模擬登入（直接返回成功）
  static Future<Session> login(String email, String password) async {
    initializeMock(
      isLoggedIn: true,
      email: email,
      name: '測試用戶',
    );
    
    return Session(
      $id: 'test-session-id',
      $createdAt: DateTime.now().toIso8601String(),
      $updatedAt: DateTime.now().toIso8601String(),
      userId: 'test-user-id',
      providerUid: '',
      expire: DateTime.now().add(const Duration(days: 7)).toIso8601String(),
      provider: 'email',
      providerAccessToken: '',
      providerRefreshToken: '',
      providerAccessTokenExpiry: '',
      ip: '127.0.0.1',
      osCode: 'android',
      osName: 'Android',
      osVersion: '14',
      clientType: '',
      clientCode: '',
      clientName: '',
      clientVersion: '',
      clientEngine: '',
      clientEngineVersion: '',
      deviceName: 'Test Device',
      deviceBrand: 'Test',
      deviceModel: 'Pixel 9a',
      countryCode: 'TW',
      countryName: 'Taiwan',
      current: true,
      factors: [],
      secret: '',
      mfaUpdatedAt: '',
    );
  }

  /// 模擬註冊
  static Future<User> register(String email, String password, String name) async {
    initializeMock(
      isLoggedIn: true,
      email: email,
      name: name,
    );
    return _mockUser!;
  }

  /// 模擬 Google 登入
  static Future<void> signInWithGoogle() async {
    initializeMock(
      isLoggedIn: true,
      email: 'google@test.com',
      name: 'Google User',
    );
  }
}
