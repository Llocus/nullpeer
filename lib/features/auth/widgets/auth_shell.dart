import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../widgets/app_logo.dart';
import 'accessibility_button.dart';

class AuthShell extends StatelessWidget {
  const AuthShell({super.key, required this.title, required this.child, this.subtitle, this.footer});

  final String title;

  final String? subtitle;

  final Widget child;

  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppColors.background,
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      floatingActionButton: const SafeArea(child: AccessibilityButton()),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.background, AppColors.surface, AppColors.background],
          ),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.neonCyan.withValues(alpha: 0.05),
                      border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.2)),
                    ),
                    child: const AppLogo(size: 68),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.textPrimary, letterSpacing: 4),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      subtitle!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 15),
                    ),
                  ],
                  const SizedBox(height: 32),
                  Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.textPrimary.withValues(alpha: 0.08)),
                    ),
                    child: child,
                  ),
                  if (footer != null) ...[const SizedBox(height: 24), footer!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
