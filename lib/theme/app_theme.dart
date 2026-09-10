import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ethereal_drift_tokens.dart';
import '../navigation/app_page_route.dart';

enum ThemeType { dark, light, nightBlue, retroAyue, etherealDrift }

const Map<ThemeType, String> themeNames = {
  ThemeType.dark: '黑色主題',
  ThemeType.light: '白色主題',
  ThemeType.nightBlue: '夜藍主題',
  ThemeType.retroAyue: '阿月像素主題',
  ThemeType.etherealDrift: '水獺 Style',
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

  // Extended tonal-diffusion / glassmorphism tokens (Ethereal Drift + future themes).
  // Defaults fall back to `surface` so existing themes keep working unchanged.
  final Color primaryContainer;
  final Color onPrimary;
  final Color onPrimaryContainer;
  final Color primaryFixedDim;
  final Color surfaceLow;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;
  final Color surfaceContainerLow;
  final Color surfaceContainerLowest;
  final Color surfaceVariant;
  final Color onSurfaceVariant;
  final Color outline;
  final Color outlineVariant;
  final Color tertiary;
  final Color tertiaryContainer;
  final Color inversePrimary;
  final Color inverseSurface;
  final Color inverseOnSurface;
  final Color glassFill;
  final List<BoxShadow> glassShadow;
  final String? fontFamily;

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
    this.primaryContainer = const Color(0xFF000000),
    this.onPrimary = const Color(0xFFFFFFFF),
    this.onPrimaryContainer = const Color(0xFF000000),
    this.primaryFixedDim = const Color(0xFF000000),
    this.surfaceLow = const Color(0x00000000),
    this.surfaceContainer = const Color(0x00000000),
    this.surfaceContainerHigh = const Color(0x00000000),
    this.surfaceContainerHighest = const Color(0x00000000),
    this.surfaceContainerLow = const Color(0x00000000),
    this.surfaceContainerLowest = const Color(0x00000000),
    this.surfaceVariant = const Color(0x00000000),
    this.onSurfaceVariant = const Color(0xFF000000),
    this.outline = const Color(0xFF000000),
    this.outlineVariant = const Color(0x00000000),
    this.tertiary = const Color(0xFF000000),
    this.tertiaryContainer = const Color(0xFF000000),
    this.inversePrimary = const Color(0xFF000000),
    this.inverseSurface = const Color(0xFF000000),
    this.inverseOnSurface = const Color(0xFFFFFFFF),
    this.glassFill = const Color(0x99FFFFFF),
    this.glassShadow = const [],
    this.fontFamily,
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
    previewColors: [kRetroBackground, kRetroSurface, kRetroPeach, kRetroMint],
    name: '阿月像素主題',
    icon: Icons.grid_4x4_rounded,
  );

  static const ThemeConfig _etherealDriftConfig = ThemeConfig(
    primary: kDriftPrimary,
    primaryDark: kDriftPrimary,
    secondary: kDriftSecondary,
    background: kDriftBackground,
    surface: kDriftSurface,
    accent: kDriftPrimary,
    secondaryAccent: kDriftTertiary,
    error: kDriftError,
    textPrimary: kDriftOnSurface,
    textSecondary: kDriftOnSurfaceVariant,
    textMuted: kDriftOnSurfaceVariant,
    previewColors: [
      kDriftBackground,
      kDriftSurfaceContainer,
      kDriftPrimaryContainer,
      kDriftPrimary,
    ],
    name: '水獺 Style',
    icon: Icons.wb_sunny_outlined,
    primaryContainer: kDriftPrimaryContainer,
    onPrimary: kDriftOnPrimary,
    onPrimaryContainer: kDriftOnPrimaryContainer,
    primaryFixedDim: kDriftPrimaryFixedDim,
    surfaceLow: kDriftSurfaceLow,
    surfaceContainer: kDriftSurfaceContainer,
    surfaceContainerHigh: kDriftSurfaceContainerHigh,
    surfaceContainerHighest: kDriftSurfaceContainerHighest,
    surfaceContainerLow: kDriftSurfaceContainerLow,
    surfaceContainerLowest: kDriftSurfaceContainerLowest,
    surfaceVariant: kDriftSurfaceVariant,
    onSurfaceVariant: kDriftOnSurfaceVariant,
    outline: kDriftOutline,
    outlineVariant: kDriftOutlineVariant,
    tertiary: kDriftTertiary,
    tertiaryContainer: kDriftTertiaryContainer,
    inversePrimary: kDriftInversePrimary,
    inverseSurface: kDriftInverseSurface,
    inverseOnSurface: kDriftInverseOnSurface,
    glassFill: kDriftGlassFill,
    glassShadow: [
      BoxShadow(
        color: kDriftSkyBlueShadow,
        blurRadius: 50,
        offset: Offset(0, 20),
      ),
    ],
    fontFamily: kDriftFontFamily,
  );

  // Light variant of the Otter (Ethereal Drift) theme: warm cream surfaces on
  // a watercolor river background, same Otter Brown / Coral Heart brand
  // colors. Used when the in-app dark-mode toggle is off.
  static const ThemeConfig _etherealDriftLightConfig = ThemeConfig(
    primary: kDriftPrimaryLight,
    primaryDark: kDriftPrimaryLight,
    secondary: kDriftSecondaryLight,
    background: kDriftBackgroundLight,
    surface: kDriftSurfaceLight,
    accent: kDriftPrimaryLight,
    secondaryAccent: kDriftTertiaryLight,
    error: kDriftErrorLight,
    textPrimary: kDriftOnSurfaceLight,
    textSecondary: kDriftOnSurfaceVariantLight,
    textMuted: kDriftOnSurfaceVariantLight,
    previewColors: [
      kDriftBackgroundLight,
      kDriftSurfaceContainerLight,
      kDriftPrimaryContainerLight,
      kDriftPrimaryLight,
    ],
    name: '水獺 Style (淺色)',
    icon: Icons.wb_sunny_outlined,
    primaryContainer: kDriftPrimaryContainerLight,
    onPrimary: kDriftOnPrimaryLight,
    onPrimaryContainer: kDriftOnPrimaryContainerLight,
    primaryFixedDim: kDriftPrimaryFixedDimLight,
    surfaceLow: kDriftSurfaceLowLight,
    surfaceContainer: kDriftSurfaceContainerLight,
    surfaceContainerHigh: kDriftSurfaceContainerHighLight,
    surfaceContainerHighest: kDriftSurfaceContainerHighestLight,
    surfaceContainerLow: kDriftSurfaceContainerLowLight,
    surfaceContainerLowest: kDriftSurfaceContainerLowestLight,
    surfaceVariant: kDriftSurfaceVariantLight,
    onSurfaceVariant: kDriftOnSurfaceVariantLight,
    outline: kDriftOutlineLight,
    outlineVariant: kDriftOutlineVariantLight,
    tertiary: kDriftTertiaryLight,
    tertiaryContainer: kDriftTertiaryContainerLight,
    inversePrimary: kDriftInversePrimaryLight,
    inverseSurface: kDriftInverseSurfaceLight,
    inverseOnSurface: kDriftInverseOnSurfaceLight,
    glassFill: kDriftGlassFillLight,
    glassShadow: [
      BoxShadow(
        color: kDriftSkyBlueShadowLight,
        blurRadius: 50,
        offset: Offset(0, 20),
      ),
    ],
    fontFamily: kDriftFontFamily,
  );

  static const Map<ThemeType, ThemeConfig> _configs = {
    ThemeType.dark: _darkConfig,
    ThemeType.light: _lightConfig,
    ThemeType.nightBlue: _nightBlueConfig,
    ThemeType.retroAyue: _retroAyueConfig,
    ThemeType.etherealDrift: _etherealDriftConfig,
  };

  static ThemeConfig getConfig(ThemeType type, {bool? otterDarkMode}) {
    if (type == ThemeType.etherealDrift && otterDarkMode == false) {
      return _etherealDriftLightConfig;
    }
    return _configs[type] ?? _lightConfig;
  }

  static ThemeData getThemeData(ThemeType type, {bool? otterDarkMode}) {
    final config = getConfig(type, otterDarkMode: otterDarkMode);
    final isLight = type == ThemeType.light;
    final isNightBlue = type == ThemeType.nightBlue;
    final isRetro = type == ThemeType.retroAyue;
    final isDrift = type == ThemeType.etherealDrift;
    // Otter theme brightness follows the in-app toggle; other themes are
    // fixed (light/pixel/retro bright, everything else dark).
    final isOtterLight = isDrift && otterDarkMode == false;
    final scheme = ColorScheme.fromSeed(
      seedColor: config.primary,
      brightness: isLight || isRetro || isOtterLight
          ? Brightness.light
          : Brightness.dark,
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
          : isDrift
          ? config.onPrimary
          : kTextDark,
      onSecondary: isNightBlue
          ? Colors.white
          : isLight
          ? kLightTextPrimary
          : isRetro
          ? kRetroTextPrimary
          : isDrift
          ? config.onPrimary
          : kTextDark,
      onSurface: config.textPrimary,
    );

    // Ethereal Drift uses Plus Jakarta Sans via google_fonts; others use system/monospace.
    TextStyle? applyFont(TextStyle base) {
      if (isDrift) {
        return GoogleFonts.plusJakartaSans(
          fontSize: base.fontSize,
          fontWeight: base.fontWeight,
          color: base.color,
          height: base.height,
          letterSpacing: base.letterSpacing,
          decoration: base.decoration,
        );
      }
      return base.apply(fontFamily: isRetro ? 'monospace' : null);
    }

    final theme = ThemeData(
      fontFamilyFallback: const ['NotoSansTC'],
      useMaterial3: true,
      fontFamily: isDrift
          ? GoogleFonts.plusJakartaSans().fontFamily
          : (isRetro ? 'monospace' : null),
      brightness: isLight || isRetro || isOtterLight
          ? Brightness.light
          : Brightness.dark,
      scaffoldBackgroundColor: config.background,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const AppPageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: config.textPrimary,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarIconBrightness: isLight || isRetro || isOtterLight
              ? Brightness.dark
              : Brightness.light,
          statusBarBrightness: isLight || isRetro || isOtterLight
              ? Brightness.light
              : Brightness.dark,
        ),
        titleTextStyle: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w700,
            color: config.textPrimary,
            letterSpacing: 0,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: config.primary,
          foregroundColor: isRetro
              ? kRetroTextPrimary
              : isLight
              ? kLightTextPrimary
              : isDrift
              ? config.onPrimary
              : kTextDark,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              isRetro
                  ? 8
                  : isDrift
                  ? 999
                  : 14,
            ),
          ),
          textStyle: const TextStyle(fontSize: AppFontSize.medium, fontWeight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: config.textPrimary,
          side: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isDrift
                ? config.outlineVariant
                : config.textPrimary.withValues(alpha: isLight ? 0.30 : 0.40),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              isRetro
                  ? 8
                  : isDrift
                  ? 999
                  : 14,
            ),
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
            : isDrift
            ? config.surfaceContainerLow
            : const Color(0xFF2A2A2A),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 20,
          ),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : isDrift
                ? config.outlineVariant
                : config.textPrimary.withValues(alpha: isLight ? 0.12 : 0.10),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 20,
          ),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : isDrift
                ? config.outlineVariant
                : config.textPrimary.withValues(alpha: isLight ? 0.12 : 0.10),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 20,
          ),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroPeach
                : isNightBlue
                ? kNightBluePrimary
                : isDrift
                ? config.primary
                : config.textPrimary.withValues(alpha: isLight ? 0.30 : 0.55),
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 20,
          ),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : isDrift
                ? config.error
                : config.textPrimary.withValues(alpha: isLight ? 0.35 : 0.70),
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 20,
          ),
          borderSide: BorderSide(
            color: isRetro
                ? kRetroBorder
                : isNightBlue
                ? kNightBlueBorder
                : isDrift
                ? config.error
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
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? kDriftRadiusLg
                : 24,
          ),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: isRetro
            ? kRetroSurface2
            : isLight
            ? Colors.white.withValues(alpha: 0.95)
            : isDrift
            ? config.surfaceContainerHigh.withValues(alpha: 0.92)
            : kSurface2.withValues(alpha: 0.88),
        selectedItemColor: isRetro
            ? kRetroPeach
            : isLight
            ? kLightTextPrimary
            : isNightBlue
            ? kNightBluePrimary
            : isDrift
            ? config.primary
            : kBrand,
        unselectedItemColor: config.textPrimary.withValues(
          alpha: isRetro
              ? 0.6
              : isLight
              ? 0.28
              : 0.32,
        ),
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: config.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? kDriftRadiusLg
                : 28,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isRetro
            ? kRetroSurface2
            : isLight
            ? kLightSurface2
            : isDrift
            ? config.surfaceContainerHigh
            : kSurface2,
        contentTextStyle: TextStyle(color: config.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            isRetro
                ? 8
                : isDrift
                ? 999
                : 16,
          ),
        ),
      ),
      textTheme: TextTheme(
        displayLarge: applyFont(TextStyle(fontSize: AppFontSize.large, color: config.textPrimary)),
        displayMedium: applyFont(TextStyle(fontSize: AppFontSize.large, color: config.textPrimary)),
        displaySmall: applyFont(TextStyle(fontSize: AppFontSize.large, color: config.textPrimary)),
        headlineLarge: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w800,
            color: config.textPrimary,
            height: 1.12,
            letterSpacing: isDrift ? -0.02 : 0,
          ),
        ),
        headlineMedium: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: isDrift ? FontWeight.w600 : FontWeight.w800,
            color: config.textPrimary,
            height: 1.18,
            letterSpacing: isDrift ? -0.01 : 0,
          ),
        ),
        headlineSmall: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w800,
            color: config.textPrimary,
            height: 1.18,
          ),
        ),
        titleLarge: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w700,
            color: config.textPrimary,
            height: 1.25,
          ),
        ),
        titleMedium: applyFont(
          TextStyle(
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.w700,
            color: config.textPrimary,
            height: 1.3,
          ),
        ),
        titleSmall: applyFont(
          TextStyle(
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.w700,
            color: config.textSecondary,
            height: 1.35,
          ),
        ),
        bodyLarge: applyFont(
          TextStyle(
            fontSize: AppFontSize.large,
            fontWeight: FontWeight.w400,
            color: config.textSecondary,
            height: isDrift ? 1.55 : 1.55,
          ),
        ),
        bodyMedium: applyFont(
          TextStyle(
            fontSize: AppFontSize.medium,
            fontWeight: FontWeight.w400,
            color: config.textSecondary,
            height: isDrift ? 1.5 : 1.5,
          ),
        ),
        bodySmall: applyFont(
          TextStyle(
            fontSize: AppFontSize.small,
            fontWeight: FontWeight.w400,
            color: config.textMuted,
            height: 1.4,
          ),
        ),
        labelLarge: applyFont(
          TextStyle(
            fontSize: AppFontSize.medium,
            fontWeight: isDrift ? FontWeight.w700 : FontWeight.w500,
            color: config.textPrimary,
            letterSpacing: isDrift ? 0.05 : 0,
          ),
        ),
        labelMedium: applyFont(TextStyle(fontSize: AppFontSize.small, color: config.textSecondary)),
        labelSmall: applyFont(TextStyle(fontSize: AppFontSize.small, color: config.textMuted)),
      ),
      iconTheme: IconThemeData(color: config.textSecondary),
      dividerTheme: DividerThemeData(
        color: isRetro
            ? kRetroBorder
            : isNightBlue
            ? kNightBlueBorder
            : isDrift
            ? config.surfaceVariant.withValues(alpha: 0.5)
            : config.textPrimary.withValues(alpha: 0.10),
        thickness: 1,
      ),
    );
    // Material's generated primaryTextTheme otherwise reintroduces its default
    // 14/20/24/57 sizes on primary-colored surfaces.
    return theme.copyWith(
      primaryTextTheme: theme.textTheme.apply(
        bodyColor: scheme.onPrimary,
        displayColor: scheme.onPrimary,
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
  static const String _otterDarkKey = 'otter_dark_mode';

  ThemeType _currentTheme = ThemeType.etherealDrift;
  bool _enableLiquidGlass = false;
  // In-app dark-mode toggle for the Otter (Ethereal Drift) theme. Only
  // affects Otter; other themes keep their fixed brightness.
  bool _otterDarkMode = false;

  ThemeType get currentTheme => _currentTheme;
  bool get enableLiquidGlass => _enableLiquidGlass;
  bool get otterDarkMode => _otterDarkMode;

  ThemeData get themeData =>
      AppTheme.getThemeData(_currentTheme, otterDarkMode: _otterDarkMode);

  ThemeConfig get config =>
      AppTheme.getConfig(_currentTheme, otterDarkMode: _otterDarkMode);

  ThemeProvider() {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    _currentTheme = ThemeType.etherealDrift;
    _enableLiquidGlass = prefs.getBool(_liquidGlassKey) ?? false;
    _otterDarkMode = prefs.getBool(_otterDarkKey) ?? false;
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

  /// Toggles the Otter (Ethereal Drift) theme between dark and light mode.
  /// Ignored for other themes.
  Future<void> setOtterDarkMode(bool enabled) async {
    if (_otterDarkMode == enabled) return;
    _otterDarkMode = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_otterDarkKey, enabled);
    notifyListeners();
  }

  BoxDecoration getBackgroundDecoration() {
    // Otter light mode: watercolor river background, covered by a soft
    // cream tint so foreground content stays legible.
    if (_currentTheme == ThemeType.etherealDrift && !_otterDarkMode) {
      return BoxDecoration(
        image: DecorationImage(
          image: const AssetImage(kOtterBackgroundAsset),
          fit: BoxFit.cover,
          colorFilter: ColorFilter.mode(
            const Color(0xFFFFF8F0).withValues(alpha: 0.78),
            BlendMode.srcOver,
          ),
        ),
      );
    }
    // Otter dark mode: midnight-navy tonal gradient (no image).
    if (_currentTheme == ThemeType.etherealDrift && _otterDarkMode) {
      return const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0E131F), Color(0xFF161B27)],
        ),
      );
    }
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
