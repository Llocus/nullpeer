import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/expressive_panel.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

const session = Session(
  token: 't',
  userId: 'me',
  loginId: 'ABCD-EFGH-JKLM',
  handle: 'ghost#00001',
  displayName: '',
  masterPrivateKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
);

class SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.signedIn, session: session);
}

Attachment image(String seed) => Attachment(
  blobId: seed * 32,
  key: base64Encode(List.filled(32, 1)),
  digest: seed * 64,
  name: 'sticker.png',
  mime: 'image/png',
  size: 10,
  kind: AttachmentKind.image,
  preview: base64Encode(img.encodePng(img.Image(width: 48, height: 48))),
);

void main() {
  testWidgets('the sticker tab shows saved stickers, including ones still arriving from another device', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'nullpeer.stickers.me': jsonEncode({
        'stickers': [
          {'attachment': image('a').toJson(), 'added_at': 2, 'updated_at': 2},
          {'attachment': image('b').toJson(), 'added_at': 1, 'updated_at': 1},
        ],
        'removed': <String, int>{},
      }),
    });
    final local = Uint8List.fromList(img.encodePng(img.Image(width: 512, height: 512)));
    final pending = Completer<Uint8List>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(SignedIn.new),
          attachmentBytesProvider.overrideWith((ref, request) => request.attachment.blobId.startsWith('a') ? Future.value(local) : pending.future),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ExpressivePanel(onEmoji: (_) {}, onSticker: (_) {}),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('expressive_tab_sticker')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the WhatsApp tab asks for a folder, then shows the stickers in it', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final folder = Directory.systemTemp.createTempSync('stickers');
    addTearDown(() => folder.deleteSync(recursive: true));
    for (final name in ['one.webp', 'two.png']) {
      File('${folder.path}/$name').writeAsBytesSync(img.encodePng(img.Image(width: 64, height: 64)));
    }
    File('${folder.path}/notes.txt').writeAsStringSync('skip');
    SharedPreferences.setMockInitialValues({});
    Future<void> open() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWith(SignedIn.new)],
          child: MaterialApp(
            home: Scaffold(
              body: ExpressivePanel(onEmoji: (_) {}, onSticker: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expressive_tab_sticker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('💬 WhatsApp'));
      for (var round = 0; round < 10; round++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    await open();
    expect(find.byKey(const ValueKey('folder_stickers_choose')), findsOneWidget);

    SharedPreferences.setMockInitialValues({'nullpeer.whatsapp_stickers_folder': folder.path});
    await tester.pumpWidget(const SizedBox());
    await open();
    expect(find.byKey(const ValueKey('folder_sticker_one.webp')), findsOneWidget);
    expect(find.byKey(const ValueKey('folder_sticker_two.png')), findsOneWidget);
    expect(find.byKey(const ValueKey('folder_sticker_notes.txt')), findsNothing);
  });

  group('which tab the panel opens on', () {
    Future<AppPreferences> preferences() async {
      SharedPreferences.setMockInitialValues({});
      return AppPreferences(await SharedPreferences.getInstance());
    }

    Widget panel(AppPreferences preferences) => ProviderScope(
      key: UniqueKey(),
      overrides: [
        authControllerProvider.overrideWith(SignedIn.new),
        appPreferencesProvider.overrideWithValue(preferences),
        attachmentBytesProvider.overrideWith((ref, request) => Completer<Uint8List>().future),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ExpressivePanel(onEmoji: (_) {}, onSticker: (_) {}, onGif: (_) {}),
        ),
      ),
    );

    testWidgets('phones open straight on stickers, since the keyboard already has emoji', (tester) async {
      final saved = await preferences();
      await saved.setExpressiveTab('', 'emoji');
      await tester.pumpWidget(panel(saved));
      await tester.pump();
      expect(find.byType(EmojiPicker), findsNothing);
      expect(find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_StickerPicker'), findsOneWidget);
    });

    testWidgets('computers reopen the tab used last', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final saved = await preferences();
      await tester.pumpWidget(panel(saved));
      await tester.pump();
      expect(find.byType(EmojiPicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('expressive_tab_sticker')));
      await tester.pump();
      expect(find.byType(EmojiPicker), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(panel(saved));
      await tester.pump();
      expect(find.byType(EmojiPicker), findsNothing);
      await tester.tap(find.byKey(const ValueKey('expressive_tab_emoji')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(panel(saved));
      await tester.pump();
      expect(find.byType(EmojiPicker), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
