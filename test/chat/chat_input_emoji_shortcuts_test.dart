import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedOut extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.signedOut);
}

void main() {
  Future<void> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await AppPreferences.load();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appPreferencesProvider.overrideWithValue(preferences), authControllerProvider.overrideWith(_SignedOut.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox()),
                ChatInput(peerId: 'peer1', onSend: (_, _) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('ChatInput Emoji Shortcuts', () {
    testWidgets('typing :pensive: immediately converts to 😔', (tester) async {
      await pump(tester);

      final input = find.byKey(const ValueKey('chat_input'));
      expect(input, findsOneWidget);

      await tester.enterText(input, 'Feeling :pensive: today');
      await tester.pump();

      final textField = tester.widget<TextField>(input);
      expect(textField.controller?.text, 'Feeling 😔 today');
    });

    testWidgets('typing :pen displays suggestions bar and tapping one inserts emoji', (tester) async {
      await pump(tester);

      final input = find.byKey(const ValueKey('chat_input'));
      await tester.enterText(input, 'Feeling :pen');
      await tester.pump();

      final suggestions = find.byKey(const ValueKey('chat_emoji_suggestions'));
      expect(suggestions, findsOneWidget);

      final pensiveButton = find.byKey(const ValueKey('emoji_candidate_pensive'));
      expect(pensiveButton, findsOneWidget);

      await tester.tap(pensiveButton);
      await tester.pump();

      final textField = tester.widget<TextField>(input);
      expect(textField.controller?.text, 'Feeling 😔');
      expect(find.byKey(const ValueKey('chat_emoji_suggestions')), findsNothing);
    });

    testWidgets('typing multiple shortcuts converts all matches', (tester) async {
      await pump(tester);

      final input = find.byKey(const ValueKey('chat_input'));
      await tester.enterText(input, ':smile: and :fire:');
      await tester.pump();

      final textField = tester.widget<TextField>(input);
      expect(textField.controller?.text, '😄 and 🔥');
    });
  });
}
