import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/sticker_image_processor.dart';
import 'package:nullpeer/features/chat/services/whatsapp_import_service.dart';
import 'package:nullpeer/features/chat/widgets/sticker_editor_dialog.dart';

class _MemoryChatHistory implements EncryptedChatHistory {
  ChatSnapshot? savedSnapshot;

  @override
  final String userId = 'test_user';

  @override
  Future<ChatSnapshot> load() async => savedSnapshot ?? const ChatSnapshot();

  @override
  Future<void> save(ChatSnapshot snapshot) async {
    savedSnapshot = snapshot;
  }

  Future<void> clear() async {
    savedSnapshot = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StickerImageProcessor', () {
    test('resizeToStickerDimensions scales image to max 512', () {
      final largeImage = img.Image(width: 1024, height: 768);
      final resized = StickerImageProcessor.resizeToStickerDimensions(largeImage, maxDim: 512);

      expect(resized.width, 512);
      expect(resized.height, 384);
    });

    test('cropImage crops within bounds', () {
      final image = img.Image(width: 200, height: 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 200; x++) {
          image.setPixelRgba(x, y, 255, 0, 0, 255);
        }
      }
      final cropped = StickerImageProcessor.cropImage(image, 50, 50, 100, 100);

      expect(cropped.width, 100);
      expect(cropped.height, 100);
      expect(cropped.getPixel(0, 0).r, 255);
    });

    test('addWhiteOutline creates die-cut border on opaque areas', () {
      final image = img.Image(width: 50, height: 50, numChannels: 4);
      for (var y = 20; y < 30; y++) {
        for (var x = 20; x < 30; x++) {
          image.setPixelRgba(x, y, 255, 0, 0, 255);
        }
      }

      final outlined = StickerImageProcessor.addWhiteOutline(image, outlineWidth: 3);
      expect(outlined.width, 50);
      expect(outlined.height, 50);
      final outlinePixel = outlined.getPixel(18, 25);
      expect(outlinePixel.a, greaterThan(0));
      expect(outlinePixel.r, 255);
      expect(outlinePixel.g, 255);
      expect(outlinePixel.b, 255);
    });
  });

  group('WhatsAppImportService', () {
    test('parseTimestamp parses 24h and 12h formats', () {
      final dt1 = WhatsAppImportService.parseTimestamp('15/01/2023', '14:32:10');
      expect(dt1, isNotNull);
      expect(dt1!.year, 2023);
      expect(dt1.month, 1);
      expect(dt1.day, 15);
      expect(dt1.hour, 14);
      expect(dt1.minute, 32);

      final dt2 = WhatsAppImportService.parseTimestamp('01/15/23', '2:45 PM');
      expect(dt2, isNotNull);
      expect(dt2!.year, 2023);
      expect(dt2.month, 1);
      expect(dt2.day, 15);
      expect(dt2.hour, 14);
      expect(dt2.minute, 45);
    });

    test('parseText parses iOS and Android formats with multiline messages', () {
      const rawText = '''
[15/01/2023, 10:00:00] Messages and calls are end-to-end encrypted.
[15/01/2023, 10:01:05] Alice: Hello Bob!
How are you doing today?
[15/01/2023, 10:02:15] Bob: Hey Alice!
I am doing great.
15/01/2023, 10:03 - Alice: photo.jpg (file attached)
''';

      final chat = WhatsAppImportService.parseText(rawText, defaultTitle: 'Trip Discussion');

      expect(chat.title, 'Trip Discussion');
      expect(chat.participants, containsAll(['Alice', 'Bob']));
      expect(chat.messages.length, 4);

      expect(chat.messages[0].isSystem, isTrue);
      expect(chat.messages[1].sender, 'Alice');
      expect(chat.messages[1].text, 'Hello Bob!\nHow are you doing today?');
      expect(chat.messages[2].sender, 'Bob');
      expect(chat.messages[3].sender, 'Alice');
      expect(chat.messages[3].attachmentFilename, 'photo.jpg');
    });

    test('parseZip parses chat text and media from archive', () {
      final archive = Archive();
      const chatText = '12/05/2023, 18:00 - Charlie: Check this out!\n';
      archive.addFile(ArchiveFile.bytes('_chat.txt', utf8.encode(chatText)));
      final photoBytes = Uint8List.fromList([1, 2, 3, 4, 5]);
      archive.addFile(ArchiveFile.bytes('photo.jpg', photoBytes));

      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final chat = WhatsAppImportService.parseZip(zipBytes);

      expect(chat, isNotNull);
      expect(chat!.participants, ['Charlie']);
      expect(chat.messages.length, 1);
      expect(chat.messages[0].text, 'Check this out!');
      expect(chat.mediaFiles.containsKey('photo.jpg'), isTrue);
      expect(chat.mediaFiles['photo.jpg'], photoBytes);
    });

    test('importToChatHistory saves messages into EncryptedChatHistory', () async {
      final chat = WhatsAppChat(
        title: 'Project Group',
        participants: ['Dave', 'Emma'],
        messages: [
          WhatsAppMessage(timestamp: DateTime(2023, 1, 1, 12, 0), sender: 'Dave', text: 'Meeting started'),
          WhatsAppMessage(timestamp: DateTime(2023, 1, 1, 12, 5), sender: 'Emma', text: 'Joining now'),
        ],
      );

      final history = _MemoryChatHistory();
      final convId = await WhatsAppImportService.importToChatHistory(chat: chat, history: history, currentUserId: 'my_id', mySenderName: 'Emma');

      expect(history.savedSnapshot, isNotNull);
      final messages = history.savedSnapshot!.conversations[convId];
      expect(messages, isNotNull);
      expect(messages!.length, 2);
      expect(messages[0].text, 'Meeting started');
      expect(messages[0].senderId, startsWith('wa_dave'));
      expect(messages[1].text, 'Joining now');
      expect(messages[1].senderId, 'my_id');
      expect(history.savedSnapshot!.archived, contains(convId));
    });
  });

  group('StickerEditorDialog Widget', () {
    testWidgets('renders tools and allows text caption', (tester) async {
      final imgObj = img.Image(width: 100, height: 100);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          imgObj.setPixelRgba(x, y, 100, 150, 200, 255);
        }
      }
      final bytes = Uint8List.fromList(img.encodePng(imgObj));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StickerEditorDialog(imageBytes: bytes)),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Sticker Editor'), findsOneWidget);
      expect(find.text('Cutout'), findsOneWidget);
      expect(find.text('Crop'), findsOneWidget);
      expect(find.text('Outline'), findsOneWidget);
      expect(find.text('Text'), findsOneWidget);
      expect(find.byKey(const ValueKey('sticker_save_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sticker_tool_text')));
      await tester.pumpAndSettle();

      final textField = find.byKey(const ValueKey('sticker_text_field'));
      expect(textField, findsOneWidget);

      await tester.enterText(textField, 'WOW');
      await tester.pumpAndSettle();

      expect(find.text('WOW'), findsOneWidget);
    });
  });
}
