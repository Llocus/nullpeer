import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/models/photo_grouping.dart';
import 'package:nullpeer/features/chat/widgets/chat_input.dart';
import 'package:nullpeer/features/chat/widgets/expressive_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedOut extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.signedOut);
}

void main() {
  Future<void> pump(WidgetTester tester, {Future<void> Function(StickerPick)? onSticker}) async {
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
                ChatInput(peerId: 'peer1', onSend: (_, _) {}, onSendSticker: onSticker),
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

  testWidgets('the emoji mix bar stays after sending a mix, so several can go in a row, until something new is typed', (tester) async {
    final sent = <StickerPick>[];
    await pump(tester, onSticker: (pick) async => sent.add(pick));
    final input = find.byKey(const ValueKey('chat_input'));
    await tester.enterText(input, '🔥');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('emoji_mix_0')));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller?.text, isEmpty);
    await tester.tap(find.byKey(const ValueKey('emoji_mix_1')));
    await tester.pump();
    expect(sent, hasLength(2));
    await tester.enterText(input, 'oi');
    await tester.pump();
    expect(find.byKey(const ValueKey('emoji_mix_bar')), findsNothing);
  });

  test('stickers sent one after another pair up two per row', () {
    final base = DateTime(2026, 12, 10, 20).millisecondsSinceEpoch;
    ChatMessage sticker(String id, String sender, int minute) => ChatMessage(
      id: id,
      text: '',
      sentAt: base + minute * 60000,
      senderId: sender,
      content: const StickerContent(builtin: 'ghost_love'),
    );
    ChatMessage text(String id, String sender, int minute) => ChatMessage(id: id, text: 'hi', sentAt: base + minute * 60000, senderId: sender);
    final messages = [
      text('t0', 'a', 0),
      sticker('s1', 'a', 1),
      sticker('s2', 'a', 1),
      sticker('s3', 'a', 2),
      sticker('s4', 'b', 2),
      sticker('s5', 'b', 40),
      sticker('s6', 'b', 41),
    ];
    expect(pairConsecutiveStickers(messages), {1: 2, 5: 6});
  });
}
