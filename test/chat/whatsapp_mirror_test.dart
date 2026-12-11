import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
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
    var stores = 0;
    void link(WhatsAppMirror from, WhatsAppMirror to, {required bool hasFolder}) => from.attach(
      send: (type, body) async {
        await to.onFrame('me', type, jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
        return true;
      },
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

  test('the phone only reads and stores the stickers another device asks for', () async {
    final folder = [for (var index = 0; index < 5; index++) FolderSticker(ref: 'content://$index', name: '$index.webp', modified: index)];
    final phone = WhatsAppMirror('me', storage: MemoryStorage());
    var reads = 0;
    phone.attach(
      send: (type, body) async => true,
      store: (bytes) async => stored('s${reads}'),
      list: () async => folder,
      read: (sticker) async {
        reads++;
        return Uint8List.fromList([1]);
      },
    );
    await phone.refresh();
    expect(reads, 0);
    await phone.onFrame('me', WhatsAppMirror.wantFrame, {
      'keys': ['4.webp|4', '3.webp|3'],
    });
    expect(reads, 2);
    await phone.onFrame('me', WhatsAppMirror.wantFrame, {
      'keys': ['4.webp|4'],
    });
    expect(reads, 2);
  });

  test('sticker files keep their bytes and get their size from the header', () {
    final canvas = img.Image(width: 300, height: 200);
    final png = img.encodePng(canvas);
    final file = WhatsAppMirror.rawFile(png)!;
    expect(file.mime, 'image/png');
    expect((file.width, file.height), (300, 200));
    expect(identical(file.bytes, png) || file.bytes.length == png.length, isTrue);
    final gif = img.encodeGif(canvas);
    expect(WhatsAppMirror.imageSize(gif), (300, 200));
    final webpLossless = Uint8List.fromList([
      ...'RIFF'.codeUnits,
      0,
      0,
      0,
      0,
      ...'WEBP'.codeUnits,
      ...'VP8L'.codeUnits,
      0,
      0,
      0,
      0,
      0x2f,
      ...() {
        final bits = (300 - 1) | ((200 - 1) << 14);
        return [bits & 0xff, (bits >> 8) & 0xff, (bits >> 16) & 0xff, (bits >> 24) & 0xff];
      }(),
      0,
      0,
      0,
      0,
      0,
    ]);
    expect(WhatsAppMirror.imageSize(webpLossless), (300, 200));
    final webpExtended = Uint8List.fromList([
      ...'RIFF'.codeUnits,
      0,
      0,
      0,
      0,
      ...'WEBP'.codeUnits,
      ...'VP8X'.codeUnits,
      10,
      0,
      0,
      0,
      0x10,
      0,
      0,
      0,
      (512 - 1) & 0xff,
      (512 - 1) >> 8,
      0,
      (512 - 1) & 0xff,
      (512 - 1) >> 8,
      0,
    ]);
    expect(WhatsAppMirror.imageSize(webpExtended), (512, 512));
    expect(WhatsAppMirror.rawFile(Uint8List.fromList(List.filled(40, 7))), isNull);
  });

  test('real WebP sticker files report the size their decoder sees', () {
    final files = Directory('assets/emoji_mix').listSync().whereType<File>().take(5).toList();
    expect(files, isNotEmpty);
    for (final file in files) {
      final bytes = file.readAsBytesSync();
      final decoded = img.decodeWebP(bytes)!;
      expect(WhatsAppMirror.imageSize(bytes), (decoded.width, decoded.height), reason: file.path);
    }
  });
}
