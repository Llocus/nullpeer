import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/calls/services/system_call_alert.dart';
import 'package:nullpeer/features/calls/widgets/enable_calls_screen.dart';
import 'package:nullpeer/features/calls/providers/call_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAlert extends SystemCallAlert {
  FakeAlert(this.status);

  Map<String, bool?> status;
  final opened = <String>[];

  @override
  Future<Map<String, bool?>> permissionStatus() async => status;

  @override
  Future<void> openPermission(String which) async => opened.add(which);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
  });

  testWidgets('shows every permission that has a status', (tester) async {
    final alert = FakeAlert({'battery': false, 'fullscreen': true, 'lockScreen': null});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [systemCallAlertProvider.overrideWithValue(alert)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('enable_calls_battery')), findsOneWidget);
    expect(find.byKey(const ValueKey('enable_calls_fullscreen')), findsOneWidget);
    expect(find.byKey(const ValueKey('enable_calls_lockScreen')), findsOneWidget);
  });

  testWidgets('ready permission shows a check, missing one shows the button', (tester) async {
    final alert = FakeAlert({'battery': false, 'fullscreen': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [systemCallAlertProvider.overrideWithValue(alert)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('enable_calls_button_battery')), findsOneWidget);
    expect(find.byKey(const ValueKey('enable_calls_button_fullscreen')), findsNothing);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
  });

  testWidgets('done button shows later until everything is ready', (tester) async {
    final missing = FakeAlert({'battery': false, 'fullscreen': true});
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('missing'),
        overrides: [systemCallAlertProvider.overrideWithValue(missing)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Later'), findsOneWidget);

    final ready = FakeAlert({'battery': true, 'fullscreen': true});
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('ready'),
        overrides: [systemCallAlertProvider.overrideWithValue(ready)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Done!'), findsOneWidget);
  });

  testWidgets('enable button opens the matching permission', (tester) async {
    final alert = FakeAlert({'battery': false, 'fullscreen': false});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [systemCallAlertProvider.overrideWithValue(alert)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enable_calls_button_battery')));
    await tester.pumpAndSettle();
    expect(alert.opened, ['battery']);
  });

  testWidgets('unknown permission can be confirmed manually', (tester) async {
    final alert = FakeAlert({'battery': null, 'fullscreen': true});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [systemCallAlertProvider.overrideWithValue(alert)],
        child: const MaterialApp(home: EnableCallsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('I already did'), findsOneWidget);
    await tester.tap(find.text('I already did'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    expect(find.text('Done!'), findsOneWidget);
  });
}
