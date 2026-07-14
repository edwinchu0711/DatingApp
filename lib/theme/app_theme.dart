import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeType { dark, light, nightBlue, retroAyue }

const Map<ThemeType, String> themeNames = {
  ThemeType.dark: '黑色主題',
  ThemeType.light: '白色主題',
  ThemeType.nightBlue: '夜藍主題',
  ThemeType.retroAyue: '阿月像素主題',
};

const Color kBackground = Color(0xFF0D0D0D);
const Color kSurface = Color(0xFF141414);
const Color kSurface2 = Color(0xFF1A1A1A);
const Color kBrand = Color(0xFFFFF9A6);
const Color kTextPrimary = Color(0xFFFFFFFF);
const Color kTextDark = Color(0xFF0D0D0D);
const Color kBubbleUser = Color(0xFFE8E8E8);
const Color kBubbleAI = Color(0xFF1E1E1E);

const Color kLightBackground = Color(0xFFFFFFFF);
const Color kLightSurface = Color(0xFFF5F5F5);
const Color kLightSurface2 = Color(0xFFEFEFEF);
const Color kLightBrand = Color(0xFFFFF9A6);
const Color kLightTextPrimary = Color(0xFF0D0D0D);
const Color kLightTextSub = Color(0x800D0D0D);
const Color kLightBubbleAI = Color(0xFFFFF9A6);
const Color kLightBubbleUser = Color(0xFF1A1A1A);

// ── Ayue Night Blue Theme ────────────────────────────────────────
// Mirrors the visual tokens used by the local AI chat web experience.
const Color kNightBlueBackground = Color(0xFF0D1117);
const Color kNightBlueSurface = Color(0xFF161B22);
const Color kNightBlueSurface2 = Color(0xFF21262D);
const Color kNightBluePrimary = Color(0xFF58A6FF);
const Color kNightBlueSecondary = Color(0xFF238636);
const Color kNightBlueTextPrimary = Color(0xFFC9D1D9);
const Color kNightBlueTextSecondary = Color(0xFF8B949E);
const Color kNightBlueBorder = Color(0xFF30363D);
const Color kNightBlueBubbleUser = Color(0xFF1F6FEB);
const Color kNightBlueBubbleAI = Color(0xFF21262D);

// ── Ayue Retro Theme ─────────────────────────────────────────────
const Color kRetroBackground = Color(0xFFFFF8F0);
const Color kRetroSurface = Color(0xFFFFFDF9);
const Color kRetroSurface2 = Color(0xFFFFEFE2);
const Color kRetroPeach = Color(0xFFE89567);
const Color kRetroPeachLight = Color(0xFFFFDCC8);
const Color kRetroMint = Color(0xFF4CC8A5);
const Color kRetroTextPrimary = Color(0xFF55433A);
const Color kRetroTextSecondary = Color(0xFF9C7F70);
const Color kRetroBorder = Color(0xFFE7C7B3);
const Color kRetroBubbleUser = Color(0xFFE89567);
const Color kRetroBubbleAI = Color(0xFFFFFCF8);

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
  final List<Color> previewColors;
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
    required this.previewColors,
    required this.name,
    required this.icon,
  });
}

class AppTheme {
  static const Color midnight = kBackground;
  static const Color midnight2 = kSurface;
  static const Color indigo = kSurface2;
  static const Color deepPurple = kSurface2;
  static const Color primary = kBrand;
  static const Color primaryDark = kBrand;
  static const Color accent = kBrand;
  static const Color hotPink = kBrand;
  static const Color cyan = kBrand;
  static const Color textPrimary = kTextPrimary;
  static const Color textSecondary = Color(0xB3FFFFFF);
  static const Color textMuted = Color(0x66FFFFFF);

  static const ThemeConfig _darkConfig = ThemeConfig(
    primary: kBrand,
    primaryDark: kBrand,
    secondary: kTextPrimary,
    background: kBackground,
    surface: kSurface,
    accent: kBrand,
    secondaryAccent: kBrand,
    error: kBrand,
    textPrimary: kTextPrimary,
    textSecondary: textSecondary,
    textMuted: textMuted,
    previewColors: [kBackground, kSurface, kSurface2, kBrand],
    name: '黑色主題',
    icon: Icons.dark_mode,
  );

  static const ThemeConfig _lightConfig = ThemeConfig(
    primary: kLightBrand,
    primaryDark: kLightBrand,
    secondary: kLightTextPrimary,
    background: kLightBackground,
    surface: kLightSurface,
    accent: kLightBrand,
    secondaryAccent: kLightBrand,
    error: kLightTextPrimary,
    textPrimary: kLightTextPrimary,
    textSecondary: kLightTextSub,
    textMuted: Color(0x610D0D0D),
    previewColors: [
      kLightBackground,
      kLightSurface,
      kLightSurface2,
      kLightBrand,
    ],
    name: '白色主題',
    icon: Icons.light_mode,
  );

  static const ThemeConfig _nightBlueConfig = ThemeConfig(
    primary: kNightBluePrimary,
    primaryDark: kNightBlueBubbleUser,
    secondary: kNightBlueSecondary,
    background: kNightBlueBackground,
    surface: kNightBlueSurface,
    accent: kNightBluePrimary,
    secondaryAccent: kNightBlueSecondary,
    error: Color(0xFFF85149),
    textPrimary: kNightBlueTextPrimary,
    textSecondary: kNightBlueTextSecondary,
    textMuted: kNightBlueTextSecondary,
    previewColors: [
      kNightBlueBackground,
      kNightBlueSurface,
      kNightBlueBorder,
      kNightBluePrimary,
    ],
    name: '夜藍主題',
    icon: Icons.nights_stay_outlined,
  );

  static const ThemeConfig _retroAyueConfig = ThemeConfig(
    primary: kRetroPeach,
    primaryDark: kRetroPeach,
    secondary: kRetroMint,
    background: kRetroBackground,
    surface: kRetroSurface,
    accent: kRetroPeach,
    secondaryAccent: kRetroMint,
    error: Color(0xFFC45A4E),
    textPrimary: kRetroTextPrimary,
    textSecondary: kRetroTextSecondary,
    textMuted: kRetroTextSecondary,
    previewColors: [
      kRetroBackground,
      kRetroSurface,
      kRetroPeach,
      kRetroMint,
    ],
    name: '阿月像素主題',
    icon: Icons.grid_4x4_rounded,
  );

  static const Map<ThemeType, ThemeConfig> _configs = {
    ThemeType.dark: _darkConfig,
    ThemeType.light: _lightConfig,
    ThemeType.nightBlue: _nightBlueConfig,
    ThemeType.retroAyue: _retroAyueConfig,
  };

  static ThemeConfig getConfig(ThemeType type) =>
      _configs[type] ?? _lightConfig;

  static ThemeData getThemeData(ThemeType type) {
    final config = getConfig(type);
    final isLight = type == ThemeType.light;
    final isNightBlue = type == ThemeType.nightBlue;
    final isRetro = type == ThemeType.retroAyue;
    final scheme = ColorScheme.fromSeed(
      seedColor: config.primary,
      brightness: isLight || isRetro ? Brightness.light : Brightness.dark,
      primary: config.primary,
      secondary: config.accent,
      surface: config.surface,
      error: config.error,
      onPrimary: isNightBlue
          ? Colors.white
          : isLight
          ? kLightTextPrimary
          : isRetro
          ? Colors.white
          : kTextDark,
      onSecondary: isNightBlue
          ? Colors.white
          : isLight
          ? kLightTextPrimary
          : isRetro
          ? kRetroTextPrimary
          : kTextDark,
      onSurface: config.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: isRetro ? 'monospace' : null,
      brightness: isLight || isRetro ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: config.background,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: config.textPrimary,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: config.textPrimary,
          letterSpacing: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: config.primary,
          foregroundColor: isRetro
              ? kRetroTextPrimary
              : isLight
              ? kLightTextPrimary
              : kTextDark,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(isRetro ? 8 : 14),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: config.textPrimary,
          side: BorderSide(
            color: isRetro
                ? kRetroBorder
                : config.textPrimary.withValues(alpha: isLight ? 0.30 : 0.40),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(isRetro ? 8 : 14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w400),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: config.textPrimary,
          textStyle: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isRetro
            ? kRetroSurface2
            : isLight
            ? kLightSurface2
            : isNightBlue
            ? kNightBlueBackground
            : const Color(0xFF2A2A2A),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 20),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : config.textPrimary.withValues(alpha: isLight ? 0.12 : 0.10),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 20),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : config.textPrimary.withValues(alpha: isLight ? 0.12 : 0.10),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 20),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroPeach
                : isNightBlue
                ? kNightBluePrimary
                : config.textPrimary.withValues(alpha: isLight ? 0.30 : 0.55),
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 20),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : config.textPrimary.withValues(alpha: isLight ? 0.35 : 0.70),
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 20),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : config.textPrimary.withValues(alpha: isLight ? 0.35 : 0.70),
          ),
        ),
        labelStyle: TextStyle(color: config.textSecondary),
        hintStyle: TextStyle(color: config.textMuted),
        prefixIconColor: config.textMuted,
        suffixIconColor: config.textMuted,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: config.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 24),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: isRetro
            ? kRetroSurface2
            : isLight
            ? Colors.white.withValues(alpha: 0.95)
            : kSurface2.withValues(alpha: 0.88),
        selectedItemColor: isRetro
            ? kRetroPeach
            : isLight
            ? kLightTextPrimary
            : isNightBlue
            ? kNightBluePrimary
            : kBrand,
        unselectedItemColor: config.textPrimary.withValues(
          alpha: isRetro ? 0.6 : isLight ? 0.28 : 0.32,
        ),
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: config.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 28),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isRetro
            ? kRetroSurface2
            : isLight
            ? kLightSurface2
            : kSurface2,
        contentTextStyle: TextStyle(color: config.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isRetro ? 8 : 16),
        ),
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: config.textPrimary,
          height: 1.12,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: config.textPrimary,
          height: 1.14,
        ),
        headlineSmall: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: config.textPrimary,
          height: 1.18,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: config.textPrimary,
          height: 1.25,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: config.textPrimary,
          height: 1.3,
        ),
        titleSmall: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: config.textSecondary,
          height: 1.35,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: config.textSecondary,
          height: 1.55,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: config.textSecondary,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: config.textMuted,
          height: 1.4,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: config.textPrimary,
        ),
      ).apply(fontFamily: isRetro ? 'monospace' : null),
      iconTheme: IconThemeData(color: config.textSecondary),
      dividerTheme: DividerThemeData(
        color: isRetro
            ? kRetroBorder
            : isNightBlue
            ? kNightBlueBorder
            : config.textPrimary.withValues(alpha: 0.10),
        thickness: 1,
      ),
    );
  }

  static List<Color> getThemePreviewColors(ThemeType type) {
    return getConfig(type).previewColors;
  }

  static IconData getThemeIcon(ThemeType type) => getConfig(type).icon;
}

class ThemeProvider extends ChangeNotifier {
  static const String _themeKey = 'selected_theme';
  static const String _liquidGlassKey = 'enable_liquid_glass';

  ThemeType _currentTheme = ThemeType.light;
  bool _enableLiquidGlass = true;

  ThemeType get currentTheme => _currentTheme;
  bool get enableLiquidGlass => _enableLiquidGlass;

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
    }
    _enableLiquidGlass = prefs.getBool(_liquidGlassKey) ?? true;
    notifyListeners();
  }

  Future<void> setTheme(ThemeType theme) async {
    if (_currentTheme == theme) return;
    _currentTheme = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeKey, theme.index);
    notifyListeners();
  }

  Future<void> setLiquidGlassEnabled(bool enabled) async {
    if (_enableLiquidGlass == enabled) return;
    _enableLiquidGlass = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_liquidGlassKey, enabled);
    notifyListeners();
  }

  BoxDecoration getBackgroundDecoration() {
    return BoxDecoration(color: config.background);
  }

  List<BoxShadow> getCardShadow() {
    if (_currentTheme == ThemeType.dark ||
        _currentTheme == ThemeType.nightBlue ||
        _currentTheme == ThemeType.retroAyue) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
        ),
      ];
    }
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.06),
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
    ];
  }

  BoxDecoration getGlassDecoration({
    double radius = 24,
    double opacity = 0.052,
  }) {
    return BoxDecoration(
      color: config.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: config.textPrimary.withValues(alpha: 0.12)),
      boxShadow: getCardShadow(),
    );
  }
}
