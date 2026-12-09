import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/library/models/library_item.dart';
import 'package:flutter_test/flutter_test.dart';

Attachment file(String id, String name, String mime, int size, {AttachmentKind kind = AttachmentKind.file}) =>
    Attachment(blobId: id * 32, key: 'k', digest: 'd' * 64, name: name, mime: mime, size: size, kind: kind);

ChatMessage message(String id, int at, Attachment attachment, {String sender = 'bob', MessageContent? content, bool viewOnce = false}) =>
    ChatMessage(id: id, text: '', sentAt: at, senderId: sender, attachment: attachment, content: content, viewOnce: viewOnce);

void main() {
  final photo = file('a', 'Praia.jpg', 'image/jpeg', 300, kind: AttachmentKind.image);
  final video = file('b', 'clip.mp4', 'video/mp4', 9000);
  final report = file('c', 'relatório.pdf', 'application/pdf', 1200);
  final sticker = file('d', 'sticker.png', 'image/png', 50, kind: AttachmentKind.image);
  final secret = file('e', 'secret.jpg', 'image/jpeg', 50, kind: AttachmentKind.image);

  final conversations = {
    'bob': [
      message('1', 10, photo),
      message('2', 20, report),
      message('3', 30, sticker, content: const StickerContent(builtin: 'x')),
      message('4', 40, secret, viewOnce: true),
    ],
    'carol': [message('5', 50, video, sender: 'carol'), message('6', 60, photo, sender: 'me')],
  };

  test('collects each file once, newest copy wins, and skips stickers and one-time media', () {
    final items = collectLibrary(
      conversations,
      {
        photo.blobId: MediaNotes.of(name: 'Férias', tags: ['Praia', '#praia', 'verão'], category: 'Viagens'),
      },
      {photo.blobId, report.blobId},
    );
    expect(items.map((item) => item.attachment.blobId).toSet(), {photo.blobId, video.blobId, report.blobId});
    final picture = items.firstWhere((item) => item.attachment == photo);
    expect(picture.conversation, 'carol');
    expect(picture.name, 'Férias');
    expect(picture.notes.tags, ['praia', 'verão']);
    expect(items.firstWhere((item) => item.attachment == video).kind, MediaKind.video);
    expect(items.firstWhere((item) => item.attachment == report).kind, MediaKind.document);
  });

  test('filters by device, kind, text without accents, tag and sorts', () {
    final items = collectLibrary(
      conversations,
      {
        photo.blobId: MediaNotes.of(tags: ['viagem']),
      },
      {photo.blobId, report.blobId},
    );
    String name(String id) => id == 'bob' ? 'Bob' : 'Carol';
    expect(const LibraryFilter().apply(items, name).length, 2);
    expect(const LibraryFilter(storedOnly: false).apply(items, name).map((item) => item.attachment.blobId), [photo.blobId, video.blobId, report.blobId]);
    expect(const LibraryFilter(storedOnly: false, order: LibraryOrder.size, ascending: true).apply(items, name).first.attachment.blobId, photo.blobId);
    expect(const LibraryFilter(query: 'relatorio').apply(items, name).single.attachment.blobId, report.blobId);
    expect(const LibraryFilter(query: 'carol praia').apply(items, name).single.attachment.blobId, photo.blobId);
    expect(const LibraryFilter(tag: 'viagem').apply(items, name).single.attachment.blobId, photo.blobId);
    expect(const LibraryFilter(storedOnly: false, kind: MediaKind.video).apply(items, name).single.attachment.blobId, video.blobId);
  });
}
