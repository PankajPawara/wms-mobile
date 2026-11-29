import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Primary — Deep Purple (matches mockup)
  static const Color primary = Color(0xFF5B21B6);
  static const Color primaryDark = Color(0xFF4C1D95);
  static const Color primaryMid = Color(0xFF7C3AED);
  static const Color primaryLight = Color(0xFFEDE9FD);

  // Home action card backgrounds
  static const Color cardBlue = Color(0xFFDBEAFE);
  static const Color cardBlueDark = Color(0xFF1D4ED8);
  static const Color cardGreen = Color(0xFFDCFCE7);
  static const Color cardGreenDark = Color(0xFF15803D);
  static const Color cardPurple = Color(0xFFEDE9FD);
  static const Color cardPurpleDark = Color(0xFF5B21B6);

  // Status colors
  static const Color success = Color(0xFF16A34A);
  static const Color successLight = Color(0xFFDCFCE7);
  static const Color warning = Color(0xFFD97706);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerLight = Color(0xFFFEE2E2);
  static const Color info = Color(0xFF0EA5E9);
  static const Color infoLight = Color(0xFFE0F2FE);

  // Neutrals
  static const Color textPrimary = Color(0xFF111827);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color textDisabled = Color(0xFFD1D5DB);
  static const Color background = Color(0xFFF3F4F6);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5E7EB);
  static const Color borderDark = Color(0xFFD1D5DB);
  static const Color divider = Color(0xFFF3F4F6);

  // Scanner
  static const Color scannerOverlay = Color(0xCC000000);
  static const Color scannerBorder = Color(0xFF5B21B6);
  static const Color scannerLine = Color(0xFFEF4444);

  // Login redesign tokens
  static const Color loginPrimaryPurple = Color(0xFF5B21B6);
  static const Color loginDeepPurple = Color(0xFF4C1D95);
  static const Color loginBrightPurple = Color(0xFF6D28D9);
  static const double loginBgOverlayOpacity = 0.78;
  static const Color loginPageTint = Color(0xFFF0E7FA);
  static const Color loginCardSurface = Color(0xFFFFFFFF);
  static const Color loginInputFill = Color(0xFFF2EAFB);
  static const Color loginInputBorder = Color(0xFFD8C4F0);
  static const Color loginTitleText = Color(0xFF2D1745);
  static const Color loginSubtitleText = Color(0xFF74618D);
  static const Color loginDarkBg = Color(0xFF140D21);
  static const Color loginDarkSurface = Color(0xFF1E1530);
  static const Color loginDarkInputFill = Color(0xFF2A1D42);
  static const Color loginDarkInputBorder = Color(0xFF4C3575);
  static const Color loginDarkSubtitleText = Color(0xFFC4B5FD);

  // Dark-mode readable accent purple (WCAG contrast on dark surfaces)
  static const Color darkPrimaryAccent = Color(0xFFA78BFA);

  // Card shadow
  static const Color cardShadow = Color(0x14000000);

  /// Returns [lightTint] in light mode and a dark-appropriate translucent
  /// wash of [accent] in dark mode so tinted cards/chips never blind the eye.
  static Color adaptiveTint(
    BuildContext context,
    Color lightTint,
    Color accent, {
    double darkAlpha = 0.18,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? accent.withValues(alpha: darkAlpha) : lightTint;
  }

  /// Returns a theme-readable foreground for [accent] on dark or light surfaces.
  static Color adaptivePrimary(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? darkPrimaryAccent : primary;
  }
}
