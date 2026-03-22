import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 主題類型
enum ThemeType {
  dreamyPurple,    // 夢幻紫
  coralOrange,     // 珊瑚暖橘
  sageGreen,       // 鼠尾草綠 × 奶油白
  midnightBlue,    // 午夜深藍 × 星砂金
}

/// 主題名稱對應
const Map<ThemeType, String> themeNames = {
  ThemeType.dreamyPurple: '夢幻紫',
  ThemeType.coralOrange: '珊瑚暖橘',
  ThemeType.sageGreen: '鼠尾草綠',
  ThemeType.midnightBlue: '午夜深藍',
};

/// 應用程式主題管理器
class AppTheme {
  // ===== 夢幻紫 =====
  static const Color _purplePrimary = Color(0xFF6B5B95);
  static const Color _purpleSecondary = Color(0xFFB8A9C9);
  static const Color _purpleBackground = Color(0xFFF3E5F5);
  static const Color _purpleAccent = Color(0xFFE1BEE7);
  static const Color _purpleError = Color(0xFFE53935);

  // ===== 珊瑚暖橘 =====
  static const Color _orangePrimary = Color(0xFFFF7043);
  static const Color _orangeSecondary = Color(0xFFFFAB91);
  static const Color _orangeBackground = Color(0xFFFFF3E0);
  static const Color _orangeAccent = Color(0xFFFFD54F);
  static const Color _orangeError = Color(0xFFC62828);

  // ===== 鼠尾草綠 =====
  static const Color _greenPrimary = Color(0xFF7A9E7E);
  static const Color _greenSecondary = Color(0xFFA8C2AB);
  static const Color _greenBackground = Color(0xFFF5F5DC);
  static const Color _greenAccent = Color(0xFFD4C4A8);
  static const Color _greenError = Color(0xFFBF360C);

  // ===== 午夜深藍 =====
  static const Color _bluePrimary = Color(0xFF1A237E);
  static const Color _blueSecondary = Color(0xFF3949AB);
  static const Color _blueBackground = Color(0xFFE8EAF6);
  static const Color _blueAccent = Color(0xFFC9A227);
  static const Color _blueError = Color(0xFFFF5252);

  /// 取得指定主題的 ThemeData
  static ThemeData getThemeData(ThemeType type) {
    switch (type) {
      case ThemeType.dreamyPurple:
        return _buildTheme(
          primary: _purplePrimary,
          secondary: _purpleSecondary,
          background: _purpleBackground,
          accent: _purpleAccent,
          error: _purpleError,
        );
      case ThemeType.coralOrange:
        return _buildTheme(
          primary: _orangePrimary,
          secondary: _orangeSecondary,
          background: _orangeBackground,
          accent: _orangeAccent,
          error: _orangeError,
        );
      case ThemeType.sageGreen:
        return _buildTheme(
          primary: _greenPrimary,
          secondary: _greenSecondary,
          background: _greenBackground,
          accent: _greenAccent,
          error: _greenError,
        );
      case ThemeType.midnightBlue:
        return _buildTheme(
          primary: _bluePrimary,
          secondary: _blueSecondary,
          background: _blueBackground,
          accent: _blueAccent,
          error: _blueError,
          isDark: false, // 目前保持淺色模式
        );
    }
  }

  /// 建立 ThemeData
  static ThemeData _buildTheme({
    required Color primary,
    required Color secondary,
    required Color background,
    required Color accent,
    required Color error,
    bool isDark = false,
  }) {
    final Brightness brightness = isDark ? Brightness.dark : Brightness.light;
    
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: brightness,
        primary: primary,
        secondary: secondary,
        error: error,
        surface: background,
      ),
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 4,
          shadowColor: primary.withOpacity(0.4),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary, width: 2),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: secondary.withOpacity(0.5)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: secondary.withOpacity(0.3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: error, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        prefixIconColor: primary,
        labelStyle: TextStyle(color: primary.withOpacity(0.7)),
      ),
      cardTheme: CardTheme(
        elevation: 4,
        shadowColor: primary.withOpacity(0.2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        color: Colors.white,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: primary,
        unselectedItemColor: Colors.grey.shade400,
        selectedLabelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        contentTextStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: primary,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: primary,
        ),
        headlineSmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: primary.withOpacity(0.9),
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: primary,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: primary.withOpacity(0.9),
        ),
        bodyLarge: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
        ),
        bodyMedium: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: Colors.grey.shade600,
        ),
      ),
    );
  }

  /// 取得主題預覽顏色
  static List<Color> getThemePreviewColors(ThemeType type) {
    switch (type) {
      case ThemeType.dreamyPurple:
        return [_purplePrimary, _purpleSecondary, _purpleAccent];
      case ThemeType.coralOrange:
        return [_orangePrimary, _orangeSecondary, _orangeAccent];
      case ThemeType.sageGreen:
        return [_greenPrimary, _greenSecondary, _greenAccent];
      case ThemeType.midnightBlue:
        return [_bluePrimary, _blueSecondary, _blueAccent];
    }
  }
}

/// 主題 Provider
class ThemeProvider extends ChangeNotifier {
  static const String _themeKey = 'selected_theme';
  
  ThemeType _currentTheme = ThemeType.sageGreen; // 預設使用鼠尾草綠
  
  ThemeType get currentTheme => _currentTheme;
  
  ThemeData get themeData => AppTheme.getThemeData(_currentTheme);

  ThemeProvider() {
    _loadTheme();
  }

  /// 載入儲存的主題
  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIndex = prefs.getInt(_themeKey);
    if (themeIndex != null && themeIndex < ThemeType.values.length) {
      _currentTheme = ThemeType.values[themeIndex];
      notifyListeners();
    }
  }

  /// 切換主題
  Future<void> setTheme(ThemeType theme) async {
    if (_currentTheme != theme) {
      _currentTheme = theme;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_themeKey, theme.index);
      notifyListeners();
    }
  }
}
