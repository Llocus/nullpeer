import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const Color neonCyan = Color(0xFF00E5FF);
  static const Color cyanSecondary = Color(0xFF00A3B8);

  static const Color neonRed = Colors.redAccent;
  static const Color neonGreen = Colors.greenAccent;

  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Color(0xFF8B93A0);
  static const Color textMuted = Color(0xFF999999);

  static const Color background = Color(0xFF0D1117);
  static const Color surface = Color(0xFF161B22);
  static const Color surfaceElevated = Color(0xFF1E1F22);
  static const Color serverBackground = Color(0xFF0F0F0F);
  static const Color sidePanel = Color(0xFF141414);
  static const Color mainBackground = Color(0xFF1B1B1B);
  static const Color chatBackground = Color(0xFF1E1E1E);
  static const Color bubbleFriend = Color(0xFF232323);
  static const Color dialogBackground = Color(0xFF2B2D31);

  static const Color border = Color(0xFF2A2A2A);

  static const Color statusAway = Color(0xFFFAA61A);
  static const Color searchField = Color(0xFF101010);
  static const Color menuText = Color(0xFFDBDEE1);
  static const Color menuIcon = Color(0xFFB5BAC1);
  static const Color profileBanner = Color(0xFF00A8FC);
  static const Color addServer = Color(0xFF23A55A);
  static const Color attachmentBackground = Color(0xFF2C2C2C);

  static const List<Color> identityPalette = [
    Color(0xFF5865F2),
    Color(0xFF3BA55D),
    Color(0xFFEB459E),
    Color(0xFFF0B232),
    Color(0xFF00A3B8),
    Color(0xFFED4245),
    Color(0xFF9B59B6),
    Color(0xFF1ABC9C),
  ];

  static Color forId(String id) {
    var hash = 0;
    for (final unit in id.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return identityPalette[hash % identityPalette.length];
  }
}

class AppTheme {
  AppTheme._();

  static ThemeData dark({Color accent = AppColors.neonCyan}) {
    const scheme = ColorScheme.dark(
      primary: AppColors.neonCyan,
      onPrimary: Colors.black,
      secondary: AppColors.neonCyan,
      surface: AppColors.surface,
      onSurface: Colors.white,
      error: AppColors.neonRed,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: scheme.copyWith(primary: accent, secondary: accent),
      scaffoldBackgroundColor: AppColors.background,
      focusColor: accent.withValues(alpha: 0.28),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
      fontFamily: 'sans-serif',
      fontFamilyFallback: const ['system-ui', 'sans-serif', 'Noto Color Emoji', 'Apple Color Emoji', 'Segoe UI Emoji'],
      appBarTheme: const AppBarTheme(backgroundColor: AppColors.background, foregroundColor: AppColors.textPrimary, elevation: 0, centerTitle: false),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceElevated,
        contentTextStyle: const TextStyle(color: AppColors.textPrimary),
      ),
    );
  }
}
