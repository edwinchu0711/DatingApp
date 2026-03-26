import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeType {
  dreamyPurple, // 夢幻紫
  coralOrange, // 珊瑚暖橘
  sageGreen, // 鼠尾草綠 × 奶油白
  midnightBlue, // 午夜深藍 × 星砂金
  sakuraPink,   // 櫻花粉
  oceanBreeze,  // 海洋微風
  mintGreen,    // 薄荷綠
  sunsetGold,   // 夕陽金
}

/// 主題名稱對應
const Map<ThemeType, String> themeNames = {
  ThemeType.dreamyPurple: '夢幻紫',
  ThemeType.coralOrange: '珊瑚暖橘',
  ThemeType.sageGreen: '鼠尾草綠',
  ThemeType.midnightBlue: '午夜深藍',
  ThemeType.sakuraPink: '櫻花粉',
  ThemeType.oceanBreeze: '海洋微風',
  ThemeType.mintGreen: '薄荷綠',
  ThemeType.sunsetGold: '夕陽金',
};

/// 完整的主題設定資料
class ThemeConfig {
  final Color primary;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color accent;
  final Color error;
  final Color textPrimary;
  final Color textSecondary;
  final List<Color> gradientColors;
  final String name;
  final IconData icon;

  const ThemeConfig({
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.accent,
    required this.error,
    required this.textPrimary,
    required this.textSecondary,
    required this.gradientColors,
    required this.name,
    required this.icon,
  });
}

/// 應用程式主題管理器
class AppTheme {
  // ===== 夢幻紫 =====
  static final ThemeConfig _dreamyPurple = ThemeConfig(
    primary: const Color(0xFF6B5B95),
    secondary: const Color(0xFFB8A9C9),
    background: const Color(0xFFF8F5FB),
    surface: Colors.white,
    accent: const Color(0xFFE1BEE7),
    error: const Color(0xFFE53935),
    textPrimary: const Color(0xFF2D1F4F),
    textSecondary: const Color(0xFF6B5B95),
    gradientColors: [
      const Color(0xFFF3E5F5),
      const Color(0xFFF8F5FB),
      Colors.white,
    ],
    name: '夢幻紫',
    icon: Icons.auto_awesome,
  );

  // ===== 珊瑚暖橘 =====
  static final ThemeConfig _coralOrange = ThemeConfig(
    primary: const Color(0xFFFF7043),
    secondary: const Color(0xFFFFAB91),
    background: const Color(0xFFFFFAF5),
    surface: Colors.white,
    accent: const Color(0xFFFFD54F),
    error: const Color(0xFFC62828),
    textPrimary: const Color(0xFFBF360C),
    textSecondary: const Color(0xFFFF7043),
    gradientColors: [
      const Color(0xFFFFF3E0),
      const Color(0xFFFFFAF5),
      Colors.white,
    ],
    name: '珊瑚暖橘',
    icon: Icons.wb_sunny,
  );

  // ===== 鼠尾草綠 =====
  static final ThemeConfig _sageGreen = ThemeConfig(
    primary: const Color(0xFF7A9E7E),
    secondary: const Color(0xFFA8C2AB),
    background: const Color(0xFFF8F9F5),
    surface: Colors.white,
    accent: const Color(0xFFD4C4A8),
    error: const Color(0xFFBF360C),
    textPrimary: const Color(0xFF2E4A30),
    textSecondary: const Color(0xFF7A9E7E),
    gradientColors: [
      const Color(0xFFF5F5DC),
      const Color(0xFFF8F9F5),
      Colors.white,
    ],
    name: '鼠尾草綠',
    icon: Icons.eco,
  );

  // ===== 午夜深藍 =====
  static final ThemeConfig _midnightBlue = ThemeConfig(
    primary: const Color(0xFF1A237E),
    secondary: const Color(0xFF3949AB),
    background: const Color(0xFFF5F6FA),
    surface: Colors.white,
    accent: const Color(0xFFC9A227),
    error: const Color(0xFFFF5252),
    textPrimary: const Color(0xFF0D1642),
    textSecondary: const Color(0xFF3949AB),
    gradientColors: [
      const Color(0xFFE8EAF6),
      const Color(0xFFF5F6FA),
      Colors.white,
    ],
    name: '午夜深藍',
    icon: Icons.nights_stay,
  );

  // ===== 櫻花粉 =====
  static final ThemeConfig _sakuraPink = ThemeConfig(
    primary: const Color(0xFFFFB7B2),
    secondary: const Color(0xFFFFDAC1),
    background: const Color(0xFFFFF0F5),
    surface: Colors.white,
    accent: const Color(0xFFFF9AA2),
    error: const Color(0xFFE57373),
    textPrimary: const Color(0xFF880E4F),
    textSecondary: const Color(0xFFFFB7B2),
    gradientColors: [
      const Color(0xFFFFF0F5),
      const Color(0xFFFFF5EE),
      Colors.white,
    ],
    name: '櫻花粉',
    icon: Icons.favorite,
  );

  // ===== 海洋微風 (水藍) =====
  static final ThemeConfig _oceanBreeze = ThemeConfig(
    primary: const Color(0xFF4FC3F7),
    secondary: const Color(0xFF81D4FA),
    background: const Color(0xFFE1F5FE),
    surface: Colors.white,
    accent: const Color(0xFF039BE5),
    error: const Color(0xFFE53935),
    textPrimary: const Color(0xFF01579B),
    textSecondary: const Color(0xFF4FC3F7),
    gradientColors: [
      const Color(0xFFE1F5FE),
      const Color(0xFFF1F8E9),
      Colors.white,
    ],
    name: '海洋微風',
    icon: Icons.waves,
  );

  // ===== 薄荷綠 =====
  static final ThemeConfig _mintGreen = ThemeConfig(
    primary: const Color(0xFF80CBC4),
    secondary: const Color(0xFFB2DFDB),
    background: const Color(0xFFE0F2F1),
    surface: Colors.white,
    accent: const Color(0xFF009688),
    error: const Color(0xFFE57373),
    textPrimary: const Color(0xFF004D40),
    textSecondary: const Color(0xFF80CBC4),
    gradientColors: [
      const Color(0xFFE0F2F1),
      const Color(0xFFF1F8E9),
      Colors.white,
    ],
    name: '薄荷綠',
    icon: Icons.spa,
  );

  // ===== 夕陽金 =====
  static final ThemeConfig _sunsetGold = ThemeConfig(
    primary: const Color(0xFFFFB300),
    secondary: const Color(0xFFFFE082),
    background: const Color(0xFFFFF8E1),
    surface: Colors.white,
    accent: const Color(0xFFFF8F00),
    error: const Color(0xFFE53935),
    textPrimary: const Color(0xFFFF6F00),
    textSecondary: const Color(0xFFFFB300),
    gradientColors: [
      const Color(0xFFFFF8E1),
      const Color(0xFFFFF3E0),
      Colors.white,
    ],
    name: '夕陽金',
    icon: Icons.brightness_5,
  );

  /// 取得主題設定
  static ThemeConfig getConfig(ThemeType type) {
    switch (type) {
      case ThemeType.dreamyPurple:
        return _dreamyPurple;
      case ThemeType.coralOrange:
        return _coralOrange;
      case ThemeType.sageGreen:
        return _sageGreen;
      case ThemeType.midnightBlue:
        return _midnightBlue;
      case ThemeType.sakuraPink:
        return _sakuraPink;
      case ThemeType.oceanBreeze:
        return _oceanBreeze;
      case ThemeType.mintGreen:
        return _mintGreen;
      case ThemeType.sunsetGold:
        return _sunsetGold;
    }
  }

  /// 取得指定主題的 ThemeData
  static ThemeData getThemeData(ThemeType type) {
    final config = getConfig(type);
    final brightness = Brightness.light;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: config.background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: config.primary,
        brightness: brightness,
        primary: config.primary,
        secondary: config.secondary,
        surface: config.surface,
        error: config.error,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: config.textPrimary,
      ),
      // AppBar 主題
      appBarTheme: AppBarTheme(
        backgroundColor: config.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 2,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: Colors.white,
          letterSpacing: 0.5,
        ),
      ),
      // 主要按鈕主題
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: config.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          shadowColor: config.primary.withOpacity(0.4),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ),
      // 外框按鈕主題
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: config.primary,
          side: BorderSide(color: config.primary, width: 2),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      // 文字按鈕主題
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: config.primary,
          textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      // 填充輸入框主題 (現代化設計)
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: config.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: config.secondary.withOpacity(0.3),
            width: 1.5,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: config.primary, width: 2.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: config.error, width: 2),
        ),
        prefixIconColor: config.secondary,
        suffixIconColor: config.secondary,
        labelStyle: TextStyle(
          color: config.textSecondary.withOpacity(0.7),
          fontSize: 14,
        ),
        hintStyle: TextStyle(
          color: config.textSecondary.withOpacity(0.5),
          fontSize: 14,
        ),
        // 浮動標籤樣式
        floatingLabelStyle: TextStyle(
          color: config.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
      // 卡片主題 - 更柔和陰影與更大圓角
      cardTheme: CardThemeData(
        elevation: 8,
        shadowColor: config.primary.withOpacity(0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        color: config.surface,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      // 底部導航主題
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: config.surface,
        selectedItemColor: config.primary,
        unselectedItemColor: config.textSecondary.withOpacity(0.5),
        selectedLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      // TabBar 主題
      tabBarTheme: TabBarThemeData(
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white70,
        indicatorColor: Colors.white,
        indicatorSize: TabBarIndicatorSize.tab,
        labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      // Snackbar 主題
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: config.textPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentTextStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      // 文字主題
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: config.textPrimary,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: config.textPrimary,
          letterSpacing: -0.5,
        ),
        headlineSmall: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: config.textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: config.textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: config.textPrimary,
        ),
        titleSmall: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: config.textSecondary,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: config.textPrimary,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: config.textPrimary.withOpacity(0.8),
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: config.textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: config.primary,
        ),
      ),
      // 圖示主題
      iconTheme: IconThemeData(color: config.textSecondary, size: 24),
      primaryIconTheme: IconThemeData(color: config.primary, size: 24),
      // 分隔線主題
      dividerTheme: DividerThemeData(
        color: config.secondary.withOpacity(0.2),
        thickness: 1,
        space: 16,
      ),
      // 對話框主題
      dialogTheme: DialogThemeData(
        backgroundColor: config.surface,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  /// 取得主題預覽資料
  static List<Color> getThemePreviewColors(ThemeType type) {
    final config = getConfig(type);
    return [config.primary, config.secondary, config.accent];
  }

  /// 取得主題圖示
  static IconData getThemeIcon(ThemeType type) {
    return getConfig(type).icon;
  }
}

/// 主題 Provider
class ThemeProvider extends ChangeNotifier {
  static const String _themeKey = 'selected_theme';

  ThemeType _currentTheme = ThemeType.sageGreen;

  ThemeType get currentTheme => _currentTheme;

  ThemeData get themeData => AppTheme.getThemeData(_currentTheme);

  ThemeConfig get config => AppTheme.getConfig(_currentTheme);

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

  /// 取得背景漸層
  LinearGradient getBackgroundGradient() {
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: config.gradientColors,
      stops: const [0.0, 0.5, 1.0],
    );
  }

  /// 取得卡片陰影
  List<BoxShadow> getCardShadow() {
    return [
      BoxShadow(
        color: config.primary.withOpacity(0.1),
        blurRadius: 20,
        spreadRadius: 0,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: config.primary.withOpacity(0.05),
        blurRadius: 40,
        spreadRadius: -5,
        offset: const Offset(0, 20),
      ),
    ];
  }

  /// 取得玻璃擬態裝飾
  BoxDecoration getGlassDecoration({double opacity = 0.7}) {
    return BoxDecoration(
      color: config.surface.withOpacity(opacity),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withOpacity(0.5), width: 1),
      boxShadow: [
        BoxShadow(
          color: config.primary.withOpacity(0.1),
          blurRadius: 20,
          spreadRadius: 0,
        ),
      ],
    );
  }
}
