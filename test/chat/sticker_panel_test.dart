import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/expressive_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expressive_tab_sticker')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
