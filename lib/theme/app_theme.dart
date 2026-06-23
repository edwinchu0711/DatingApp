import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeType {
  dreamyPurple,
  coralOrange,
  sageGreen,
  midnightBlue,
  sakuraPink,
  oceanBreeze,
  mintGreen,
  sunsetGold,
}

const Map<ThemeType, String> themeNames = {
  ThemeType.dreamyPurple: 'AI 深夜配對',
  ThemeType.coralOrange: '霓虹暖橘',
  ThemeType.sageGreen: '霧感鼠尾草',
  ThemeType.midnightBlue: '午夜藍調',
  ThemeType.sakuraPink: '櫻花粉霧',
  ThemeType.oceanBreeze: '海風藍光',
  ThemeType.mintGreen: '薄荷微光',
  ThemeType.sunsetGold: '日落金',
};

class ThemeConfig {
  final Color primary;
  final Color primaryDark;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color accent;
  final Color secondaryAccent;
  final Color error;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final List<Color> gradientColors;
  final String name;
  final IconData icon;

  const ThemeConfig({
    required this.primary,
    required this.primaryDark,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.accent,
    required this.secondaryAccent,
    required this.error,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.gradientColors,
    required this.name,
    required this.icon,
  });
}

class AppTheme {
  static const Color midnight = Color(0xFF120B24);
  static const Color midnight2 = Color(0xFF1A1233);
  static const Color indigo = Color(0xFF241447);
  static const Color deepPurple = Color(0xFF3A1D63);
  static const Color primary = Color(0xFF8B5CF6);
  static const Color primaryDark = Color(0xFF6D4CC2);
  static const Color accent = Color(0xFFFF8BD1);
  static const Color hotPink = Color(0xFFEC4899);
  static const Color cyan = Color(0xFF7DD3FC);
  static const Color textPrimary = Color(0xFFF4EEFF);
  static const Color textSecondary = Color(0xFFC9BFE8);
  static const Color textMuted = Color(0xFF9E92BD);

  static const ThemeConfig _dreamyPurple = ThemeConfig(
    primary: primary,
    primaryDark: primaryDark,
    secondary: Color(0xFFD8C7FF),
    background: midnight,
    surface: Color(0x1AFFFFFF),
    accent: accent,
    secondaryAccent: cyan,
    error: Color(0xFFFF6B8A),
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textMuted: textMuted,
    gradientColors: [midnight, midnight2, indigo, deepPurple],
    name: 'AI 深夜配對',
    icon: Icons.auto_awesome,
  );

  static const Map<ThemeType, ThemeConfig> _configs = {
    ThemeType.dreamyPurple: _dreamyPurple,
    ThemeType.coralOrange: ThemeConfig(
      primary: Color(0xFFFF7A59),
      primaryDark: Color(0xFFC74C37),
      secondary: Color(0xFFFFC9B9),
      background: Color(0xFF180D22),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFFFFB86B),
      secondaryAccent: Color(0xFFFF8BD1),
      error: Color(0xFFFF6B6B),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF160D22), Color(0xFF30132B), Color(0xFF4A1F3A)],
      name: '霓虹暖橘',
      icon: Icons.wb_sunny,
    ),
    ThemeType.sageGreen: ThemeConfig(
      primary: Color(0xFF8DD6B5),
      primaryDark: Color(0xFF4F9A78),
      secondary: Color(0xFFCBEFDF),
      background: Color(0xFF091B22),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFFD8C7FF),
      secondaryAccent: Color(0xFF7DD3FC),
      error: Color(0xFFFF7A7A),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF09151E), Color(0xFF102B32), Color(0xFF173D39)],
      name: '霧感鼠尾草',
      icon: Icons.eco,
    ),
    ThemeType.midnightBlue: ThemeConfig(
      primary: Color(0xFF7DD3FC),
      primaryDark: Color(0xFF3B82F6),
      secondary: Color(0xFFD8C7FF),
      background: Color(0xFF071225),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFF8B5CF6),
      secondaryAccent: Color(0xFFFF8BD1),
      error: Color(0xFFFF6B8A),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF071225), Color(0xFF101B3F), Color(0xFF1D2A63)],
      name: '午夜藍調',
      icon: Icons.nights_stay,
    ),
    ThemeType.sakuraPink: ThemeConfig(
      primary: Color(0xFFFF8BD1),
      primaryDark: Color(0xFFDB5BA9),
      secondary: Color(0xFFFFD7EF),
      background: Color(0xFF1B0D22),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFF8B5CF6),
      secondaryAccent: Color(0xFF7DD3FC),
      error: Color(0xFFFF6B6B),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF1B0D22), Color(0xFF331436), Color(0xFF4A194F)],
      name: '櫻花粉霧',
      icon: Icons.favorite,
    ),
    ThemeType.oceanBreeze: ThemeConfig(
      primary: Color(0xFF4FC3F7),
      primaryDark: Color(0xFF0284C7),
      secondary: Color(0xFFBDEBFF),
      background: Color(0xFF061826),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFFA78BFA),
      secondaryAccent: Color(0xFFFF8BD1),
      error: Color(0xFFFF6B8A),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF061826), Color(0xFF0B2840), Color(0xFF123C57)],
      name: '海風藍光',
      icon: Icons.waves,
    ),
    ThemeType.mintGreen: ThemeConfig(
      primary: Color(0xFF7FE7C6),
      primaryDark: Color(0xFF14B8A6),
      secondary: Color(0xFFD0FFF1),
      background: Color(0xFF071C1C),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFF8B5CF6),
      secondaryAccent: Color(0xFF7DD3FC),
      error: Color(0xFFFF6B8A),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF071C1C), Color(0xFF0E302E), Color(0xFF17463F)],
      name: '薄荷微光',
      icon: Icons.spa,
    ),
    ThemeType.sunsetGold: ThemeConfig(
      primary: Color(0xFFFACC15),
      primaryDark: Color(0xFFD97706),
      secondary: Color(0xFFFFE7A3),
      background: Color(0xFF18111F),
      surface: Color(0x1AFFFFFF),
      accent: Color(0xFFFF8BD1),
      secondaryAccent: Color(0xFF7DD3FC),
      error: Color(0xFFFF6B6B),
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      gradientColors: [Color(0xFF18111F), Color(0xFF32212E), Color(0xFF4A332B)],
      name: '日落金',
      icon: Icons.brightness_5,
    ),
  };

  static ThemeConfig getConfig(ThemeType type) =>
      _configs[type] ?? _dreamyPurple;

  static ThemeData getThemeData(ThemeType type) {
    final config = getConfig(type);
    final scheme = ColorScheme.fromSeed(
      seedColor: config.primary,
      brightness: Brightness.dark,
      primary: config.primary,
      secondary: config.accent,
      surface: config.surface,
      error: config.error,
      onPrimary: Colors.white,
      onSecondary: Colors.white,
      onSurface: config.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: config.background,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: config.textPrimary,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          letterSpacing: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: config.primary.withValues(alpha: 0.55),
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: config.textPrimary,
          side: BorderSide(color: Colors.white.withValues(alpha: 0.13)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: config.secondary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.055),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(
            color: config.primary.withValues(alpha: 0.42),
            width: 1.6,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: config.error),
        ),
        labelStyle: TextStyle(color: config.textSecondary),
        hintStyle: TextStyle(color: config.textMuted),
        prefixIconColor: config.textMuted,
        suffixIconColor: config.textMuted,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white.withValues(alpha: 0.052),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.055),
        selectedItemColor: Colors.white,
        unselectedItemColor: config.textMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF1A1233).withValues(alpha: 0.78),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF241447),
        contentTextStyle: const TextStyle(color: textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: textPrimary,
          height: 1.12,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: textPrimary,
          height: 1.14,
        ),
        headlineSmall: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: textPrimary,
          height: 1.18,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          height: 1.25,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          height: 1.3,
        ),
        titleSmall: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: textSecondary,
          height: 1.35,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: textSecondary,
          height: 1.55,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: textSecondary,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: textMuted,
          height: 1.4,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
      ),
      iconTheme: IconThemeData(color: config.textSecondary),
      dividerTheme: DividerThemeData(
        color: Colors.white.withValues(alpha: 0.10),
        thickness: 1,
      ),
    );
  }

  static List<Color> getThemePreviewColors(ThemeType type) {
    final config = getConfig(type);
    return [
      config.background,
      config.primary,
      config.accent,
      config.secondaryAccent,
    ];
  }

  static IconData getThemeIcon(ThemeType type) => getConfig(type).icon;
}

class ThemeProvider extends ChangeNotifier {
  static const String _themeKey = 'selected_theme';

  ThemeType _currentTheme = ThemeType.dreamyPurple;

  ThemeType get currentTheme => _currentTheme;

  ThemeData get themeData => AppTheme.getThemeData(_currentTheme);

  ThemeConfig get config => AppTheme.getConfig(_currentTheme);

  ThemeProvider() {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIndex = prefs.getInt(_themeKey);
    if (themeIndex != null && themeIndex < ThemeType.values.length) {
      _currentTheme = ThemeType.values[themeIndex];
      notifyListeners();
    }
  }

  Future<void> setTheme(ThemeType theme) async {
    if (_currentTheme == theme) return;
    _currentTheme = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeKey, theme.index);
    notifyListeners();
  }

  LinearGradient getBackgroundGradient() {
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: config.gradientColors,
    );
  }

  List<BoxShadow> getCardShadow() {
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.25),
        blurRadius: 50,
        offset: const Offset(0, 20),
      ),
      BoxShadow(
        color: config.primary.withValues(alpha: 0.14),
        blurRadius: 34,
        offset: const Offset(0, 12),
      ),
    ];
  }

  BoxDecoration getGlassDecoration({
    double radius = 24,
    double opacity = 0.052,
  }) {
    return BoxDecoration(
      color: Colors.white.withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      boxShadow: getCardShadow(),
    );
  }
}
