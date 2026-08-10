import 'package:flutter/material.dart';

import '../../theme/ethereal_drift_tokens.dart';

class DreamyColors {
  static const kBackground = Color(0xFF0D0D0D);
  static const kSurface = Color(0xFF141414);
  static const kSurface2 = Color(0xFF1A1A1A);
  static const kBrand = Color(0xFFFFF9A6);
  static const kTextPrimary = Color(0xFFFFFFFF);
  static const kTextDark = Color(0xFF0D0D0D);
  static const kBubbleUser = Color(0xFFE8E8E8);
  static const kBubbleAI = Color(0xFF1E1E1E);

  static const kLightBackground = Color(0xFFFFFFFF);
  static const kLightSurface = Color(0xFFF5F5F5);
  static const kLightSurface2 = Color(0xFFEFEFEF);
  static const kLightBrand = Color(0xFFFFF9A6);
  static const kLightTextPrimary = Color(0xFF0D0D0D);
  static const kLightTextSub = Color(0x800D0D0D);
  static const kLightBubbleAI = Color(0xFFFFF9A6);
  static const kLightBubbleUser = Color(0xFF1A1A1A);

  static const kNightBlueBackground = Color(0xFF0D1117);
  static const kNightBlueSurface = Color(0xFF161B22);
  static const kNightBlueSurface2 = Color(0xFF21262D);
  static const kNightBluePrimary = Color(0xFF58A6FF);
  static const kNightBlueSecondary = Color(0xFF238636);
  static const kNightBlueTextPrimary = Color(0xFFC9D1D9);
  static const kNightBlueTextSecondary = Color(0xFF8B949E);
  static const kNightBlueBorder = Color(0xFF30363D);
  static const kNightBlueBubbleUser = Color(0xFF1F6FEB);
  static const kNightBlueBubbleAI = Color(0xFF21262D);

  static const kRetroBackground = Color(0xFFFFF8F0);
  static const kRetroSurface = Color(0xFFFFFDF9);
  static const kRetroSurface2 = Color(0xFFFFEFE2);
  static const kRetroPeach = Color(0xFFE89567);
  static const kRetroMint = Color(0xFF4CC8A5);
  static const kRetroTextPrimary = Color(0xFF55433A);
  static const kRetroTextSecondary = Color(0xFF9C7F70);
  static const kRetroBorder = Color(0xFFE7C7B3);
  static const kRetroBubbleUser = Color(0xFFE89567);
  static const kRetroBubbleAI = Color(0xFFFFFCF8);

  static const midnight = kLightBackground;
  static const midnight2 = kLightSurface;
  static const indigo = kLightSurface2;
  static const deepPurple = kLightSurface2;
  static const primary = kLightBrand;
  static const primaryDark = kLightBrand;
  static const accent = kLightBrand;
  static const hotPink = kLightBrand;
  static const cyan = kLightBrand;
  static const textPrimary = kLightTextPrimary;
  static const textSecondary = kLightTextSub;
  static const textMuted = Color(0x610D0D0D);

  static const brandShadow = BoxShadow(
    color: Color(0x1A000000),
    blurRadius: 6,
    offset: Offset(0, 2),
  );

  static bool isRetro(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kRetroPeach;

  /// True when the Otter (Ethereal Drift) theme is in light mode. Resolves
  /// via the current [Theme]'s brightness so it reacts to the in-app
  /// dark-mode toggle without rebuilding widgets that capture `kDrift*`.
  static bool isOtterLight(BuildContext context) =>
      isEtherealDrift(context) &&
      Theme.of(context).brightness == Brightness.light;

  static bool isLight(BuildContext context) =>
      !isRetro(context) &&
      !isEtherealDrift(context) &&
      Theme.of(context).brightness == Brightness.light;

  static bool isNightBlue(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kNightBluePrimary;

  static bool isEtherealDrift(BuildContext context) =>
      Theme.of(context).colorScheme.primary == kDriftPrimary;

  static Color background(BuildContext context) => isRetro(context)
      ? kRetroBackground
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftBackgroundLight
            : kDriftBackground)
      : isLight(context)
      ? kLightBackground
      : isNightBlue(context)
      ? kNightBlueBackground
      : kBackground;

  static Color surface(BuildContext context) => isRetro(context)
      ? kRetroSurface
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceLight
            : kDriftSurface)
      : isLight(context)
      ? kLightSurface
      : isNightBlue(context)
      ? kNightBlueSurface
      : kSurface;

  static Color surface2(BuildContext context) => isRetro(context)
      ? kRetroSurface2
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceContainerLight
            : kDriftSurfaceContainer)
      : isLight(context)
      ? kLightSurface2
      : isNightBlue(context)
      ? kNightBlueSurface2
      : kSurface2;

  static Color brand(BuildContext context) => isRetro(context)
      ? kRetroPeach
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryLight
            : kDriftPrimary)
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color textPrimaryColor(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceLight
            : kDriftOnSurface)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color textSubColor(BuildContext context) => isRetro(context)
      ? kRetroTextSecondary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceVariantLight
            : kDriftOnSurfaceVariant)
      : isLight(context)
      ? kLightTextSub
      : isNightBlue(context)
      ? kNightBlueTextSecondary
      : kTextPrimary.withValues(alpha: 0.72);

  static Color bubbleAI(BuildContext context) => isRetro(context)
      ? kRetroBubbleAI
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftSurfaceContainerLight
            : kDriftSurfaceContainer)
      : isLight(context)
      ? kLightBubbleAI
      : isNightBlue(context)
      ? kNightBlueBubbleAI
      : kBubbleAI;

  static Color bubbleUser(BuildContext context) => isRetro(context)
      ? kRetroBubbleUser
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : isLight(context)
      ? kLightBubbleUser
      : isNightBlue(context)
      ? kNightBlueBubbleUser
      : kBubbleUser;

  static Color userBubbleText(BuildContext context) => isRetro(context)
      ? Colors.white
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : isLight(context) || isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color aiBubbleText(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnSurfaceLight
            : kDriftOnSurface)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBlueTextPrimary
      : kTextPrimary;

  static Color avatarFill(BuildContext context) => isRetro(context)
      ? kRetroPeach
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : isLight(context)
      ? kLightTextPrimary
      : isNightBlue(context)
      ? kNightBluePrimary
      : kBrand;

  static Color avatarIcon(BuildContext context) => isRetro(context)
      ? Colors.white
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : isLight(context)
      ? kLightBrand
      : isNightBlue(context)
      ? Colors.white
      : kTextDark;

  static Color border(BuildContext context) => isRetro(context)
      ? kRetroBorder
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOutlineVariantLight
            : kDriftOutlineVariant)
      : isNightBlue(context)
      ? kNightBlueBorder
      : textPrimaryColor(
          context,
        ).withValues(alpha: isLight(context) ? 0.12 : 0.07);

  /// Otter primary container (user bubble / filled accents), brightness-aware.
  static Color primaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryContainerLight
            : kDriftPrimaryContainer)
      : brand(context);

  /// Otter tertiary (Coral Heart — likes / matches), brightness-aware.
  static Color tertiary(BuildContext context) => isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryLight
            : kDriftTertiary)
      : brand(context);

  /// Otter tertiary container, brightness-aware.
  static Color tertiaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryContainerLight
            : kDriftTertiaryContainer)
      : brand(context);

  /// Otter primary fixed dim, brightness-aware.
  static Color primaryFixedDim(BuildContext context) => isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftPrimaryFixedDimLight
            : kDriftPrimaryFixedDim)
      : brand(context);

  /// Otter tertiary fixed dim, brightness-aware.
  static Color tertiaryFixedDim(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftTertiaryFixedDimLight
            : kDriftTertiaryFixedDim)
      : brand(context);

  /// Otter on-primary-container (text on filled primary surfaces), brightness-aware.
  static Color onPrimaryContainer(BuildContext context) =>
      isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryContainerLight
            : kDriftOnPrimaryContainer)
      : Colors.white;

  static Color brandForeground(BuildContext context) => isRetro(context)
      ? kRetroTextPrimary
      : isEtherealDrift(context)
      ? (Theme.of(context).brightness == Brightness.light
            ? kDriftOnPrimaryLight
            : kDriftOnPrimary)
      : isNightBlue(context)
      ? Colors.white
      : isLight(context)
      ? kLightTextPrimary
      : kTextDark;

  static List<BoxShadow> cardShadow(BuildContext context) {
    if (!isLight(context) && !isEtherealDrift(context)) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
        ),
      ];
    }
    if (isEtherealDrift(context)) {
      return [
        BoxShadow(
          color: OtterTokens.of(context).warmShadow,
          blurRadius: 30,
          offset: const Offset(0, 10),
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

  static List<BoxShadow> brandShadowFor(BuildContext context) {
    if (!isLight(context) && !isEtherealDrift(context)) {
      return const [
        BoxShadow(
          color: Colors.transparent,
          blurRadius: 0,
          offset: Offset.zero,
        ),
      ];
    }
    if (isEtherealDrift(context)) {
      return [
        BoxShadow(
          color: OtterTokens.of(context).warmShadow,
          blurRadius: 30,
          offset: const Offset(0, 10),
        ),
      ];
    }
    return const [brandShadow];
  }
}
