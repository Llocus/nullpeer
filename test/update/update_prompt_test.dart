import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/update/update_controller.dart';
import 'package:nullpeer/features/update/update_models.dart';
import 'package:nullpeer/features/update/update_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class StaticAuth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.signedOut);

  void become(AuthStatus status) => state = AuthState(status: status);
}

class OfferedUpdate extends UpdateController {
  @override
  UpdateState build() => const UpdateState();

  void offer() => state = const UpdateState(
    phase: UpdatePhase.ready,
    offer: UpdateOffer(
      release: Release(
        platform: 'linux',
        kind: ReleaseKind.full,
        version: '9.0.0',
        build: 900,
        patch: 0,
        arch: '',
        title: 'NullPeer 9.0.0',
        changelog: 'news',
        fileName: 'nullpeer-linux-9.0.0+900.tar.gz',
        size: 10,
        sha256: '',
        signature: '',
        storeUrl: '',
      ),
      mandatory: false,
      downloadPath: '/api/updates/download/linux/x',
    ),
  );
}

void main() {
  testWidgets('an update dialog closed by signing in comes back once you are in', (tester) async {
    final container = ProviderContainer(
      overrides: [authControllerProvider.overrideWith(StaticAuth.new), updateControllerProvider.overrideWith(OfferedUpdate.new)],
    );
    addTearDown(container.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          home: const UpdatePrompt(child: Scaffold(body: SizedBox())),
        ),
      ),
    );
    (container.read(updateControllerProvider.notifier) as OfferedUpdate).offer();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
    navigator.currentState!.popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsNothing);
    (container.read(authControllerProvider.notifier) as StaticAuth).become(AuthStatus.signedIn);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
  });
}
