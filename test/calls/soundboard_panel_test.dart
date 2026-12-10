import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/calls/providers/soundboard_providers.dart';
import 'package:nullpeer/features/calls/widgets/soundboard_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the soundboard lists the built-in sounds and a volume control', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [soundboardSoundsProvider.overrideWith((ref) async => builtinSounds())],
        child: const MaterialApp(home: Scaffold(body: SoundboardPanel(deafened: false))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('soundboard_panel')), findsOneWidget);
    for (final sound in builtinSounds()) {
      expect(find.byKey(ValueKey('soundboard_${sound.id}')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('soundboard_volume')), findsOneWidget);
  });

  testWidgets('the soundboard button opens the panel', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [soundboardSoundsProvider.overrideWith((ref) async => builtinSounds())],
        child: const MaterialApp(
          home: Scaffold(body: Center(child: SoundboardButton(size: 52, deafened: false, enabled: true))),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('call_soundboard')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('soundboard_panel')), findsOneWidget);
  });
}
