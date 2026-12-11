import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/services/folder_stickers.dart';
import 'package:nullpeer/features/chat/services/whatsapp_mirror.dart';

class MemoryStorage extends FlutterSecureStorage {
  MemoryStorage();

  final values = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

Attachment stored(String seed) => Attachment(
  blobId: seed.padRight(32, '0'),
  key: base64Encode(List.filled(32, 1)),
  digest: seed.padRight(64, '0'),
  name: 'sticker.webp',
  mime: 'image/webp',
  size: 10,
  kind: AttachmentKind.image,
);

void main() {
  test('the WhatsApp stickers folder on the phone shows up on the computer, and follows removals', () async {
    var folder = [const FolderSticker(ref: 'content://a', name: 'a.webp', modified: 2), const FolderSticker(ref: 'content://b', name: 'b.webp', modified: 1)];
    final phone = WhatsAppMirror('me', storage: MemoryStorage());
    final computer = WhatsAppMirror('me', storage: MemoryStorage());
    final fetched = <String>[];
    var stores = 0;
    void link(WhatsAppMirror from, WhatsAppMirror to, {required bool hasFolder}) => from.attach(
      send: (type, body) async {
        await to.onFrame('me', type, jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
        return true;
      },
      fetch: (attachment) async => fetched.add(attachment.blobId),
      store: (bytes) async => stored('${utf8.decode(bytes)}${stores++}'),
      list: () async => hasFolder ? folder : const [],
      read: (sticker) async => Uint8List.fromList(utf8.encode(sticker.name[0])),
    );
    link(phone, computer, hasFolder: true);
    link(computer, phone, hasFolder: false);

    await phone.refresh();
    await Future<void>.delayed(Duration.zero);
    final mirrored = await computer.mirrored();
    expect(mirrored.map((sticker) => sticker.key), ['a.webp|2', 'b.webp|1']);
    expect(fetched, hasLength(2));
    expect(await computer.blobIds(), {for (final sticker in mirrored) sticker.attachment.blobId});

    await phone.refresh();
    expect(stores, 2);

    folder = [folder.first];
    await phone.refresh();
    expect((await computer.mirrored()).map((sticker) => sticker.key), ['a.webp|2']);
    expect(await phone.mirrored(), isEmpty);
  });

  test('frames from another account are ignored', () async {
    final computer = WhatsAppMirror('me', storage: MemoryStorage());
    await computer.onFrame('mallory', WhatsAppMirror.itemsFrame, {
      'items': [
        {'k': 'x.webp|1', 'a': stored('x').toJson()},
      ],
    });
    expect(await computer.mirrored(), isEmpty);
  });
}
