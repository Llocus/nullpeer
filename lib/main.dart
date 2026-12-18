import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/ui/app_scroll_behavior.dart';
import 'core/app_navigator.dart';
import 'core/files/file_export.dart';
import 'core/accessibility/accessibility_service.dart';
import 'core/background/background_session.dart';
import 'core/i18n/translations.dart';
import 'core/lock/app_lock.dart';
import 'core/platform/desktop_window.dart';
import 'core/platform/file_descriptor_limit.dart';
import 'core/platform/minimal_background_mode.dart';
import 'core/preferences/app_preferences.dart';
import 'core/preferences/preferences_provider.dart';
import 'core/theme.dart';
import 'features/auth/providers/auth_providers.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/media/services/desktop_video_player.dart';
import 'features/lock/lock_screen.dart';
import 'features/security/widgets/initial_permissions_gate.dart';
import 'features/settings/providers/appearance_provider.dart';
import 'features/update/update_platform.dart';
import 'features/update/update_prompt.dart';
import 'widgets/app_logo.dart';
import 'core/platform/desktop_entry.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) await recoverInstalledData();
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows)) DesktopVideoPlayer.register();
  raiseFileDescriptorLimit();
  DesktopWindow.init();
  unawaited(DesktopEntry.repair());
  MinimalBackgroundMode.initialize();
  final lock = AppLock();
  final (_, _, _, preferences, _) = await (
    I18n.instance.load(),
    initializeDateFormatting(),
    AccessibilityService().load(),
    AppPreferences.load(),
    lock.load(),
  ).wait;
  chosenMediaFolder = preferences.mediaFolder;
  final container = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences), appLockProvider.overrideWithValue(lock)]);
  container.listen(backgroundSessionProvider, (_, _) {});
  runApp(UncontrolledProviderScope(container: container, child: const App()));
}

MediaQueryData _scaled(MediaQueryData data, double scale) =>
    scale == 1 ? data : data.copyWith(textScaler: TextScaler.linear(data.textScaler.scale(14) / 14 * scale));

void _rebuildEverything() {
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
}

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(authControllerProvider.select((auth) => auth.status));
    ref.listen(authControllerProvider.select((auth) => auth.status), (previous, next) {
      if (previous != next && previous != AuthStatus.bootstrapping) appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    });
    final look = ref.watch(appearanceProvider);
    ref.listen(appearanceProvider.select((s) => (s.palette, s.accent, s.font)), (previous, next) {
      if (previous != next) _rebuildEverything();
    });
    return ListenableBuilder(
      listenable: Listenable.merge([AccessibilityService(), I18n.instance]),
      builder: (context, _) => MaterialApp(
        title: 'NullPeer',
        navigatorKey: appNavigatorKey,
        debugShowCheckedModeBanner: false,
        scrollBehavior: const AppScrollBehavior(),
        theme: AppTheme.build(palette: look.palette, accent: look.accent, fontFamily: look.font.family),
        locale: I18n.instance.locale,
        supportedLocales: I18n.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: _scaled(AccessibilityService().prefs.applyTo(MediaQuery.of(context)), look.font.scale),
          child: LockHost(child: child!),
        ),
        home: KeyedSubtree(
          key: ValueKey('${status.name}-${I18n.instance.current}'),
          child: UpdatePrompt(
            child: InitialPermissionsGate(
              child: switch (status) {
                AuthStatus.bootstrapping => const _SplashScreen(),
                AuthStatus.signedOut => const LoginScreen(),
                AuthStatus.signedIn => const HomeScreen(),
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [AppLogo(size: 96), SizedBox(height: 28), CircularProgressIndicator()]),
      ),
    );
  }
}
