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

  static bool isOtterLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static bool isLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static bool isRetro(BuildContext context) => false;
  static bool isNightBlue(BuildContext context) => false;
  static bool isEtherealDrift(BuildContext context) => true;

  static Color background(BuildContext context) =>
      OtterTokens.of(context).background;

  static Color surface(BuildContext context) => OtterTokens.of(context).surface;

  static Color surface2(BuildContext context) =>
      OtterTokens.of(context).surfaceContainer;

  static Color brand(BuildContext context) => OtterTokens.of(context).primary;

  static Color textPrimaryColor(BuildContext context) =>
      OtterTokens.of(context).onSurface;

  static Color textSubColor(BuildContext context) =>
      OtterTokens.of(context).onSurfaceVariant;

  static Color bubbleAI(BuildContext context) =>
      OtterTokens.of(context).surfaceContainer;

  static Color bubbleUser(BuildContext context) =>
      OtterTokens.of(context).primaryContainer;

  static Color userBubbleText(BuildContext context) =>
      OtterTokens.of(context).onPrimaryContainer;

  static Color aiBubbleText(BuildContext context) =>
      OtterTokens.of(context).onSurface;

  static Color avatarFill(BuildContext context) =>
      OtterTokens.of(context).primaryContainer;

  static Color avatarIcon(BuildContext context) =>
      OtterTokens.of(context).onPrimaryContainer;

  static Color border(BuildContext context) =>
      OtterTokens.of(context).outlineVariant;

  /// Otter primary container (user bubble / filled accents), brightness-aware.
  static Color primaryContainer(BuildContext context) =>
      OtterTokens.of(context).primaryContainer;

  /// Otter tertiary (Coral Heart — likes / matches), brightness-aware.
  static Color tertiary(BuildContext context) =>
      OtterTokens.of(context).tertiary;

  /// Otter tertiary container, brightness-aware.
  static Color tertiaryContainer(BuildContext context) =>
      OtterTokens.of(context).tertiaryContainer;

  /// Otter primary fixed dim, brightness-aware.
  static Color primaryFixedDim(BuildContext context) =>
      OtterTokens.of(context).primaryFixedDim;

  /// Otter tertiary fixed dim, brightness-aware.
  static Color tertiaryFixedDim(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light
      ? kDriftTertiaryFixedDimLight
      : kDriftTertiaryFixedDim;

  /// Otter on-primary-container (text on filled primary surfaces), brightness-aware.
  static Color onPrimaryContainer(BuildContext context) =>
      OtterTokens.of(context).onPrimaryContainer;

  static Color brandForeground(BuildContext context) =>
      OtterTokens.of(context).onPrimary;

  static List<BoxShadow> cardShadow(BuildContext context) {
    return [
      BoxShadow(
        color: OtterTokens.of(context).warmShadow,
        blurRadius: 30,
        offset: const Offset(0, 10),
      ),
    ];
  }

  static List<BoxShadow> brandShadowFor(BuildContext context) {
    return [
      BoxShadow(
        color: OtterTokens.of(context).warmShadow,
        blurRadius: 30,
        offset: const Offset(0, 10),
      ),
    ];
  }

  /// Background color for chat top headers (warm soft cream in light mode, surface container in dark mode).
  static Color chatHeaderBackground(BuildContext context) {
    if (isLight(context)) {
      return const Color(0xFFFFF2E6);
    }
    return surface2(context);
  }

  /// Background color for chat bottom input bars (warm soft cream in light mode, surface container in dark mode).
  static Color chatInputBackground(BuildContext context) {
    if (isLight(context)) {
      return const Color(0xFFFFF2E6);
    }
    return surface2(context);
  }

  /// Border color for chat top header and bottom input bars.
  static Color chatBarBorder(BuildContext context) {
    if (isLight(context)) {
      return const Color(0xFFE8CFBF).withValues(alpha: 0.7);
    }
    return textPrimaryColor(context).withValues(alpha: 0.15);
  }
}

/// A custom painter that draws a top border with rounded top-left and top-right corners.
class TopRoundedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double strokeWidth;

  const TopRoundedBorderPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0 || strokeWidth <= 0) return;
    final half = strokeWidth / 2.0;
    final r = radius.clamp(0.0, size.width / 2.0);

    final path = Path();
    if (r > 0) {
      path.moveTo(half, (r + half).clamp(0.0, size.height));
      path.lineTo(half, r + half);
      path.arcToPoint(
        Offset(r + half, half),
        radius: Radius.circular(r),
      );
      path.lineTo(size.width - (r + half), half);
      path.arcToPoint(
        Offset(size.width - half, r + half),
        radius: Radius.circular(r),
      );
      path.lineTo(size.width - half, (r + half).clamp(0.0, size.height));
    } else {
      path.moveTo(half, half);
      path.lineTo(size.width - half, half);
    }

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant TopRoundedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

