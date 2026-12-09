import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_input.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SignedOut extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.signedOut);
}

void main() {
  Future<List<String>> pump(WidgetTester tester, Size size) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await AppPreferences.load();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appPreferencesProvider.overrideWithValue(preferences), authControllerProvider.overrideWith(SignedOut.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox()),
                ChatInput(peerId: 'friend', onSend: (text, _) => sent.add(text)),
              ],
            ),
          ),
        ),
      ),
    );
    return sent;
  }

  testWidgets('on desktop the emoji button opens a popup above the input that inserts emojis', (tester) async {
    await pump(tester, const Size(1200, 800));
    await tester.tap(find.byKey(const ValueKey('chat_emojis')));
    await tester.pumpAndSettle();
    final popup = find.byKey(const ValueKey('expressive_flyout'));
    expect(popup, findsOneWidget);
    final box = tester.getRect(popup);
    final button = tester.getRect(find.byKey(const ValueKey('chat_emojis')));
    expect(box.bottom, lessThanOrEqualTo(button.top));
    expect(box.top, greaterThanOrEqualTo(0));
    expect(box.height, greaterThan(300));

    tester.widget<EmojiPicker>(find.byType(EmojiPicker)).onEmojiSelected!(null, const Emoji('😀', 'grinning face'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '😀');

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat_emojis')));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
  });

  testWidgets('on phones the emoji panel opens inline above the input', (tester) async {
    await pump(tester, const Size(400, 800));
    await tester.tap(find.byKey(const ValueKey('chat_emojis')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expressive_flyout')), findsNothing);
    expect(find.byType(EmojiPicker), findsOneWidget);
  });
}
