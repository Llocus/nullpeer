import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/conversation_gallery.dart';
import 'package:nullpeer/features/chat/widgets/photo_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

Attachment _media(String id, String mime, AttachmentKind kind) =>
    Attachment(blobId: id.padLeft(32, 'x'), key: 'k', digest: 'd' * 64, name: '$id.${mime.split('/').last}', mime: mime, size: 100, kind: kind);

ChatMessage _message(String id, Attachment attachment, int at) => ChatMessage(id: id, text: '', sentAt: at, senderId: 'bob', attachment: attachment);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a photo opened from a chat bubble starts at its own place among every photo and video of the chat', (tester) async {
    final messages = [
      _message('m1', _media('p1', 'image/png', AttachmentKind.image), 1),
      _message('m2', _media('v1', 'video/mp4', AttachmentKind.file), 2),
      _message('m3', _media('p2', 'image/png', AttachmentKind.image), 3),
      const ChatMessage(id: 'm4', text: 'hello', sentAt: 4, senderId: 'bob'),
      _message('m5', _media('p3', 'image/png', AttachmentKind.image), 5),
    ];
    final images = [for (final message in messages) ?message.attachment].where((attachment) => attachment.isImage);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          for (final image in images) ...[
            attachmentBytesProvider(BlobRequest(image, const ['bob'])).overrideWith((ref) async => _png),
            attachmentBytesProvider(BlobRequest(image, const [])).overrideWith((ref) async => _png),
          ],
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ConversationGallery(
              messages: messages,
              holdersOf: (message) => const ['bob'],
              child: PhotoGrid(messages: [messages[2]]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();

    expect(find.text('3 / 4'), findsOneWidget);
    expect(find.text('p2.png'), findsOneWidget);
  });
}
