import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/copy_image.dart';
import 'package:nullpeer/features/chat/widgets/fullscreen_media_viewer.dart';
import 'package:nullpeer/features/chat/widgets/message_row.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
final _other = Uint8List.fromList([..._png, 0]);
final _gif = base64Decode('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7');

Attachment _photo(String id) => Attachment(
  blobId: id.padRight(32, '0'),
  key: base64Encode(List.filled(32, 1)),
  digest: 'b' * 64,
  name: '$id.png',
  mime: 'image/png',
  size: 100,
  kind: AttachmentKind.image,
);

ChatMessage _message(String id, {String text = ''}) =>
    ChatMessage(id: id, text: text, sentAt: 1, senderId: 'friend', status: DeliveryStatus.sent, attachment: _photo(id));

final _copyLabel = tx(en: 'Copy', pt: 'Copiar', es: 'Copiar');
final _copyTextLabel = tx(en: 'Copy text', pt: 'Copiar texto', es: 'Copiar texto');

void main() {
  final copied = <Uint8List>[];

  setUp(() {
    copied.clear();
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('nullpeer/window'), (call) async {
      if (call.method != 'copyImage') return null;
      copied.add(call.arguments as Uint8List);
      return true;
    });
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          attachmentBytesProvider(BlobRequest(_photo('a'), const [])).overrideWith((ref) async => _png),
          attachmentBytesProvider(BlobRequest(_photo('b'), const [])).overrideWith((ref) async => _other),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget row(ChatMessage message, {List<ChatMessage>? photos}) => MessageRow(
    message: message,
    mine: false,
    showDate: false,
    senderName: 'Friend',
    userId: 'me',
    photos: photos,
    callbacks: MessageCallbacks(onReply: () {}, onCopy: message.text.isEmpty ? null : () {}),
  );

  testWidgets('right-clicking a lone photo copies it without losing the other actions', (tester) async {
    await show(tester, row(_message('a', text: 'caption')));
    await tester.tap(find.byKey(ValueKey('attachment_${_photo('a').blobId}')), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text(_copyTextLabel), findsOneWidget);
    expect(find.byIcon(Icons.reply_rounded), findsWidgets);
    await tester.tap(find.text(_copyLabel));
    await tester.pumpAndSettle();
    expect(copied.single, _png);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('right-clicking a grouped photo copies the one under the pointer', (tester) async {
    final messages = [_message('a'), _message('b')];
    await show(tester, row(messages.last, photos: messages));
    await tester.tap(find.byType(CopyImage).last, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_copyLabel));
    await tester.pumpAndSettle();
    expect(copied.single, _other);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('right-clicking outside the photo does not offer the last one pressed', (tester) async {
    await show(tester, row(_message('a')));
    await tester.tap(find.byKey(ValueKey('attachment_${_photo('a').blobId}')), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text(_copyLabel), findsOneWidget);
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getTopRight(find.byType(MessageRow)) + const Offset(-20, 12),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text(_copyLabel), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the open photo can be copied too', (tester) async {
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => unawaited(FullScreenMediaViewer.open(context, photos: [_photo('a')])),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 300), buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_copyLabel));
    await tester.pumpAndSettle();
    expect(copied.single, _png);
    expect(find.byType(FullScreenMediaViewer), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('other formats are copied as PNG', (tester) async {
    final png = await tester.runAsync(() => imageAsPng(_gif));
    expect(png!.sublist(1, 4), utf8.encode('PNG'));
    final frame = await tester.runAsync(() async => (await (await ui.instantiateImageCodec(png)).getNextFrame()).image);
    expect(frame!.width, 1);
  });
}
