import 'package:flutter/material.dart';

// Otter Style (A-Yue's Harbor) design system tokens.
// 1:1 from Stitch "水獺Style" project — late-night healing × warm companionship.
// Deep midnight-navy surfaces, warm Otter Brown primary, Coral Heart tertiary,
// Plus Jakarta Sans typography, squishy rounded shapes.
//
// Symbol names kept (kDrift*) so existing Ethereal Drift call sites keep working;
// only the color *values* were swapped to the Otter palette.

// ── Surface (Midnight Navy tonal layers, dark theme) ─────────────────
const Color kDriftBackground = Color(0xFF0E131F);
const Color kDriftSurface = Color(0xFF0E131F);
const Color kDriftSurfaceBright = Color(0xFF343946);
const Color kDriftSurfaceDim = Color(0xFF0E131F);
const Color kDriftSurfaceLow = Color(0xFF161B27);
const Color kDriftSurfaceContainer = Color(0xFF1A1F2B);
const Color kDriftSurfaceContainerHigh = Color(0xFF252A36);
const Color kDriftSurfaceContainerHighest = Color(0xFF303541);
const Color kDriftSurfaceContainerLow = Color(0xFF161B27);
const Color kDriftSurfaceContainerLowest = Color(0xFF090E19);
const Color kDriftSurfaceVariant = Color(0xFF303541);

// ── Primary (Otter Brown) ───────────────────────────────────────────
// Deep brown used for key interactive elements, brand iconography, heavy
// accents. `kDriftPrimary` is the brand/button color; `kDriftPrimaryContainer`
// is the light tan used for user bubbles / high-emphasis surfaces.
const Color kDriftPrimary = Color(0xFF7D5233);
const Color kDriftPrimaryContainer = Color(0xFFF4BB94);
const Color kDriftPrimaryFixed = Color(0xFFFFDCC6);
const Color kDriftPrimaryFixedDim = Color(0xFFF4BB94);
const Color kDriftOnPrimary = Color(0xFFFFCAA7);
const Color kDriftOnPrimaryContainer = Color(0xFF4A280C);
const Color kDriftOnPrimaryFixed = Color(0xFF301400);
const Color kDriftOnPrimaryFixedVariant = Color(0xFF653D20);
const Color kDriftInversePrimary = Color(0xFF805435);

// ── Secondary (Soft Cream) ──────────────────────────────────────────
const Color kDriftSecondary = Color(0xFFD2C4B2);
const Color kDriftSecondaryContainer = Color(0xFF51483A);
const Color kDriftSecondaryFixed = Color(0xFFEFE0CD);
const Color kDriftSecondaryFixedDim = Color(0xFFD2C4B2);
const Color kDriftOnSecondary = Color(0xFF372F22);
const Color kDriftOnSecondaryContainer = Color(0xFFC4B6A5);
const Color kDriftOnSecondaryFixed = Color(0xFF221A0F);
const Color kDriftOnSecondaryFixedVariant = Color(0xFF4F4538);

// ── Tertiary (Coral Heart — likes / matches / emotional CTAs) ──────
const Color kDriftTertiary = Color(0xFFF08A77);
const Color kDriftTertiaryContainer = Color(0xFF954334);
const Color kDriftTertiaryFixed = Color(0xFFFFDAD4);
const Color kDriftTertiaryFixedDim = Color(0xFFFFB4A6);
const Color kDriftOnTertiary = Color(0xFF5C190D);
const Color kDriftOnTertiaryContainer = Color(0xFFFFC8BE);
const Color kDriftOnTertiaryFixed = Color(0xFF3F0400);
const Color kDriftOnTertiaryFixedVariant = Color(0xFF7A2E21);

// ── Text / Outline ──────────────────────────────────────────────────
const Color kDriftOnBackground = Color(0xFFDEE2F3);
const Color kDriftOnSurface = Color(0xFFDEE2F3);
const Color kDriftOnSurfaceVariant = Color(0xFFD5C3B9);
const Color kDriftOutline = Color(0xFF9E8E84);
const Color kDriftOutlineVariant = Color(0xFF51443D);
const Color kDriftInverseSurface = Color(0xFFDEE2F3);
const Color kDriftInverseOnSurface = Color(0xFF2B303D);

// ── Error ───────────────────────────────────────────────────────────
const Color kDriftError = Color(0xFFFFB4AB);
const Color kDriftErrorContainer = Color(0xFF93000A);
const Color kDriftOnError = Color(0xFF690005);
const Color kDriftOnErrorContainer = Color(0xFFFFDAD6);

// ── Glassmorphism helpers (warm glow) ──────────────────────────────
// Dark translucent panels with warm-brown ambient shadow, per the Otter
// design system: "extra-diffused, low-opacity shadow tinted with the
// Primary Brown (#7D5233) to create a warm glow rather than a cold shadow."
const Color kDriftGlassFill = Color(0xCC252A36); // 80% surfaceContainerHigh
const Color kDriftGlassFillLow = Color(0x66303541); // 40% surfaceContainerHighest
const Color kDriftSkyBlueShadow = Color(0x337D5233); // 20% Otter Brown warm glow
const Color kDriftSkyBlueShadowStrong = Color(0x667D5233); // 40% Otter Brown

const String kDriftFontFamily = 'Plus Jakarta Sans';

// Spacing scale (4px base, 8pt grid — kept from prior tokens).
const double kDriftSpacingUnit = 4;
const double kDriftStackGapSm = 12;
const double kDriftStackGapMd = 24;
const double kDriftStackGapLg = 48;
const double kDriftSectionMargin = 64;
const double kDriftContainerPaddingMobile = 24;
const double kDriftContainerPaddingDesktop = 80;

// Radius scale (squishy rounded — chips 8, cards 16, sheets 24, pill 9999).
const double kDriftRadiusDefault = 16; // cards
const double kDriftRadiusLg = 24; // sheet modals / large containers
const double kDriftRadiusXl = 32; // hero containers
const double kDriftRadiusFull = 9999; // pill

// ════════════════════════════════════════════════════════════════════
//  Light mode tokens (watercolor / warm cream surfaces, same brand colors)
//  Added so the Otter theme can render both dark and light modes from the
//  same brand palette. The `kDrift*` constants above remain the dark-mode
//  defaults; OtterTokens resolves the light-mode values at runtime.
// ════════════════════════════════════════════════════════════════════

const Color kDriftBackgroundLight = Color(0xFFFFF8F0);
const Color kDriftSurfaceLight = Color(0xFFFFFDF9);
const Color kDriftSurfaceBrightLight = Color(0xFFFFFFFF);
const Color kDriftSurfaceDimLight = Color(0xFFEFE0CD);
const Color kDriftSurfaceLowLight = Color(0xFFFFFDF9);
const Color kDriftSurfaceContainerLight = Color(0xFFFFEFE2);
const Color kDriftSurfaceContainerHighLight = Color(0xFFFFE2C8);
const Color kDriftSurfaceContainerHighestLight = Color(0xFFFFDCC8);
const Color kDriftSurfaceContainerLowLight = Color(0xFFFFFDF9);
const Color kDriftSurfaceContainerLowestLight = Color(0xFFFFFFFF);
const Color kDriftSurfaceVariantLight = Color(0xFFFFEFE2);

// Primary stays Otter Brown in both modes; container lightens for contrast.
const Color kDriftPrimaryLight = Color(0xFF7D5233);
const Color kDriftPrimaryContainerLight = Color(0xFFFFDCC6);
const Color kDriftPrimaryFixedLight = Color(0xFFFFDCC6);
const Color kDriftPrimaryFixedDimLight = Color(0xFFF4BB94);
const Color kDriftOnPrimaryLight = Color(0xFFFFFFFF);
const Color kDriftOnPrimaryContainerLight = Color(0xFF4A280C);
const Color kDriftInversePrimaryLight = Color(0xFFF4BB94);

const Color kDriftSecondaryLight = Color(0xFF51483A);
const Color kDriftSecondaryContainerLight = Color(0xFFEFE0CD);
const Color kDriftOnSecondaryLight = Color(0xFFFFFFFF);
const Color kDriftOnSecondaryContainerLight = Color(0xFFC4B6A5);

const Color kDriftTertiaryLight = Color(0xFF954334);
const Color kDriftTertiaryContainerLight = Color(0xFFFFDAD4);
const Color kDriftTertiaryFixedLight = Color(0xFFFFDAD4);
const Color kDriftTertiaryFixedDimLight = Color(0xFFFFB4A6);
const Color kDriftOnTertiaryLight = Color(0xFFFFFFFF);
const Color kDriftOnTertiaryContainerLight = Color(0xFF5C190D);

const Color kDriftOnBackgroundLight = Color(0xFF55433A);
const Color kDriftOnSurfaceLight = Color(0xFF55433A);
const Color kDriftOnSurfaceVariantLight = Color(0xFF9C7F70);
const Color kDriftOutlineLight = Color(0xFF9E8E84);
const Color kDriftOutlineVariantLight = Color(0xFFE7C7B3);
const Color kDriftInverseSurfaceLight = Color(0xFFDEE2F3);
const Color kDriftInverseOnSurfaceLight = Color(0xFF2B303D);

const Color kDriftErrorLight = Color(0xFFC45A4E);
const Color kDriftErrorContainerLight = Color(0xFFFFDAD6);
const Color kDriftOnErrorLight = Color(0xFFFFFFFF);
const Color kDriftOnErrorContainerLight = Color(0xFF93000A);

// Light glass: translucent warm-white panels.
const Color kDriftGlassFillLight = Color(0xCCFFFDF9); // 80% cream
const Color kDriftGlassFillLowLight = Color(0x66FFFDF9);
const Color kDriftSkyBlueShadowLight = Color(0x1A7D5233); // 10% brown warm glow
const Color kDriftSkyBlueShadowStrongLight = Color(0x337D5233); // 20% brown

// Watercolor river-habitat background (light mode) and mascot assets.
const String kOtterBackgroundAsset = 'assets/images/otter_background_light.webp';
const String kOtterBackground2Asset = 'assets/images/otter_background_light2.webp';
const String kOtterMascot1Asset = 'assets/images/otter_mascot_1.webp';
const String kOtterMascot2Asset = 'assets/images/otter_mascot_2.webp';

/// Resolves Otter (Ethereal Drift) tokens by brightness.
///
/// Dark mode returns the `kDrift*` defaults (Midnight Navy surfaces, brown
/// accents). Light mode returns the `kDrift*Light` counterparts (warm cream
/// surfaces on a watercolor river background, same Otter Brown / Coral Heart
/// brand colors). Existing call sites that read `kDrift*` constants directly
/// keep working in dark mode unchanged; new code should prefer
/// `OtterTokens.of(context)` so it adapts to the in-app dark-mode toggle.
class OtterTokens {
  final bool isDark;

  const OtterTokens(this.isDark);

  factory OtterTokens.of(BuildContext context) {
    // Read the in-app dark-mode toggle from ThemeProvider via brightness +
    // a sentinel color we stash in the theme's primaryContainer.
    final brightness = Theme.of(context).brightness;
    return OtterTokens(brightness == Brightness.dark);
  }

  // Surface ─────────────────────────────────────────────────────────
  Color get background => isDark ? kDriftBackground : kDriftBackgroundLight;
  Color get surface => isDark ? kDriftSurface : kDriftSurfaceLight;
  Color get surfaceBright =>
      isDark ? kDriftSurfaceBright : kDriftSurfaceBrightLight;
  Color get surfaceDim => isDark ? kDriftSurfaceDim : kDriftSurfaceDimLight;
  Color get surfaceLow => isDark ? kDriftSurfaceLow : kDriftSurfaceLowLight;
  Color get surfaceContainer =>
      isDark ? kDriftSurfaceContainer : kDriftSurfaceContainerLight;
  Color get surfaceContainerHigh =>
      isDark ? kDriftSurfaceContainerHigh : kDriftSurfaceContainerHighLight;
  Color get surfaceContainerHighest =>
      isDark
          ? kDriftSurfaceContainerHighest
          : kDriftSurfaceContainerHighestLight;
  Color get surfaceContainerLow =>
      isDark ? kDriftSurfaceContainerLow : kDriftSurfaceContainerLowLight;
  Color get surfaceContainerLowest =>
      isDark
          ? kDriftSurfaceContainerLowest
          : kDriftSurfaceContainerLowestLight;
  Color get surfaceVariant =>
      isDark ? kDriftSurfaceVariant : kDriftSurfaceVariantLight;

  // Primary ────────────────────────────────────────────────────────
  Color get primary => isDark ? kDriftPrimary : kDriftPrimaryLight;
  Color get primaryContainer =>
      isDark ? kDriftPrimaryContainer : kDriftPrimaryContainerLight;
  Color get primaryFixedDim =>
      isDark ? kDriftPrimaryFixedDim : kDriftPrimaryFixedDimLight;
  Color get onPrimary => isDark ? kDriftOnPrimary : kDriftOnPrimaryLight;
  Color get onPrimaryContainer =>
      isDark ? kDriftOnPrimaryContainer : kDriftOnPrimaryContainerLight;
  Color get inversePrimary =>
      isDark ? kDriftInversePrimary : kDriftInversePrimaryLight;

  // Secondary ──────────────────────────────────────────────────────
  Color get secondary => isDark ? kDriftSecondary : kDriftSecondaryLight;
  Color get secondaryContainer =>
      isDark ? kDriftSecondaryContainer : kDriftSecondaryContainerLight;
  Color get onSecondary => isDark
      ? kDriftOnSecondary
      : kDriftOnSecondaryLight;
  Color get onSecondaryContainer =>
      isDark
          ? kDriftOnSecondaryContainer
          : kDriftOnSecondaryContainerLight;

  // Tertiary ───────────────────────────────────────────────────────
  Color get tertiary => isDark ? kDriftTertiary : kDriftTertiaryLight;
  Color get tertiaryContainer =>
      isDark ? kDriftTertiaryContainer : kDriftTertiaryContainerLight;
  Color get onTertiaryContainer =>
      isDark
          ? kDriftOnTertiaryContainer
          : kDriftOnTertiaryContainerLight;

  // Text / outline ────────────────────────────────────────────────
  Color get onBackground =>
      isDark ? kDriftOnBackground : kDriftOnBackgroundLight;
  Color get onSurface => isDark ? kDriftOnSurface : kDriftOnSurfaceLight;
  Color get onSurfaceVariant =>
      isDark ? kDriftOnSurfaceVariant : kDriftOnSurfaceVariantLight;
  Color get outline => isDark ? kDriftOutline : kDriftOutlineLight;
  Color get outlineVariant =>
      isDark ? kDriftOutlineVariant : kDriftOutlineVariantLight;
  Color get inverseSurface =>
      isDark ? kDriftInverseSurface : kDriftInverseSurfaceLight;
  Color get inverseOnSurface =>
      isDark ? kDriftInverseOnSurface : kDriftInverseOnSurfaceLight;

  // Error ─────────────────────────────────────────────────────────
  Color get error => isDark ? kDriftError : kDriftErrorLight;
  Color get errorContainer =>
      isDark ? kDriftErrorContainer : kDriftErrorContainerLight;
  Color get onError => isDark ? kDriftOnError : kDriftOnErrorLight;
  Color get onErrorContainer =>
      isDark ? kDriftOnErrorContainer : kDriftOnErrorContainerLight;

  // Glass ─────────────────────────────────────────────────────────
  Color get glassFill => isDark ? kDriftGlassFill : kDriftGlassFillLight;
  Color get glassFillLow =>
      isDark ? kDriftGlassFillLow : kDriftGlassFillLowLight;
  Color get warmShadow =>
      isDark ? kDriftSkyBlueShadow : kDriftSkyBlueShadowLight;
  Color get warmShadowStrong =>
      isDark
          ? kDriftSkyBlueShadowStrong
          : kDriftSkyBlueShadowStrongLight;

  // Background image (watercolor) — only used in light mode; dark mode
  // returns null so callers fall back to a tonal gradient.
  String? get backgroundAsset =>
      isDark ? null : kOtterBackgroundAsset;
}