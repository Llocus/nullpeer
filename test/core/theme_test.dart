import 'package:nullpeer/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppColors', () {
    test('keeps the original neon-cyan brand accent', () {
      expect(AppColors.neonCyan, const Color(0xFF00E5FF));
      expect(AppColors.cyanSecondary, const Color(0xFF00A3B8));
    });

    test('keeps the original near-black dark surfaces', () {
      expect(AppColors.background, const Color(0xFF0D1117));
      expect(AppColors.surface, const Color(0xFF161B22));
      expect(AppColors.surfaceElevated, const Color(0xFF1E1F22));
      expect(AppColors.border, const Color(0xFF2A2A2A));
    });

    test('keeps the original text colors', () {
      expect(AppColors.textPrimary, Colors.white);
      expect(AppColors.textSecondary, const Color(0xFF8B93A0));
    });
  });

  group('AppTheme.dark', () {
    test('is a dark Material 3 theme with the cyan brand', () {
      final theme = AppTheme.dark();
      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.primary, AppColors.neonCyan);
      expect(theme.colorScheme.onPrimary, Colors.black);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
      expect(theme.appBarTheme.backgroundColor, AppColors.background);
    });
  });
}
