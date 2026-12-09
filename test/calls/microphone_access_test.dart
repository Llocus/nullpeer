import 'package:nullpeer/features/calls/widgets/microphone_access.dart';
import 'package:nullpeer/features/security/models/app_permission.dart';
import 'package:nullpeer/features/security/services/permission_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePermissions implements PermissionManager {
  FakePermissions({this.applicable = true, this.outcome = PermissionOutcome.granted});

  @override
  final bool applicable;
  final PermissionOutcome outcome;
  final asked = <AppPermission>[];
  int settingsOpened = 0;

  @override
  Future<PermissionOutcome> request(AppPermission permission) async {
    asked.add(permission);
    return outcome;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<Map<AppPermission, bool>> status() async => const {};

  @override
  Future<Map<AppPermission, bool>> requestMissing() async => const {};

  @override
  Future<bool> anyPermanentlyDenied() async => false;
}

void main() {
  late FakePermissions permissions;
  late int attempts;
  late bool microphoneFails;
  bool? result;

  Future<void> run(WidgetTester tester, {required bool failsUntilGranted}) async {
    attempts = 0;
    microphoneFails = true;
    result = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [permissionManagerProvider.overrideWithValue(permissions)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async => result = await startWithMicrophone(context, ref, () async {
                  attempts++;
                  microphoneFails = failsUntilGranted ? attempts == 1 : true;
                  return !microphoneFails;
                }, microphoneFailed: () => microphoneFails),
                child: const Text('call'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('call'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks for the microphone and retries the call once granted', (tester) async {
    permissions = FakePermissions();
    await run(tester, failsUntilGranted: true);
    expect(permissions.asked, [AppPermission.microphone]);
    expect(attempts, 2);
    expect(result, isTrue);
  });

  testWidgets('a blocked microphone offers the app settings', (tester) async {
    permissions = FakePermissions(outcome: PermissionOutcome.blocked);
    await run(tester, failsUntilGranted: true);
    expect(attempts, 1);
    expect(result, isFalse);
    await tester.tap(find.text('Open settings'));
    expect(permissions.settingsOpened, 1);
  });

  testWidgets('without runtime permissions it explains and does not retry', (tester) async {
    permissions = FakePermissions(applicable: false);
    await run(tester, failsUntilGranted: true);
    expect(permissions.asked, isEmpty);
    expect(attempts, 1);
    expect(find.textContaining('Could not open the microphone'), findsOneWidget);
  });

  testWidgets('a microphone that still fails after the permission is reported', (tester) async {
    permissions = FakePermissions();
    await run(tester, failsUntilGranted: false);
    expect(attempts, 2);
    expect(find.textContaining('Could not open the microphone'), findsOneWidget);
  });
}
