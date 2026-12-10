import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/features/chat/services/sticker_library.dart';
import 'package:nullpeer/features/chat/services/sticker_pack.dart';
import 'package:nullpeer/features/chat/services/video_sticker.dart';

Uint8List png(int shade, {int side = 64}) => img.encodePng(img.Image(width: side, height: side)..clear(img.ColorRgb8(shade, 0, 0)));

Uint8List zip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('an animated WebP sticker keeps its animation', () async {
    final prepared = await StickerLibrary.prepare(File('test/fixtures/animated.webp').readAsBytesSync());
    expect(prepared.mime, 'image/webp');
    expect(prepared.name, 'sticker.webp');
    expect(img.decodeWebP(prepared.bytes)!.numFrames, greaterThan(1));
  });

  test('a .wastickers pack gives its stickers and title but not the tray icon', () async {
    final pack = await StickerPack.read(
      zip({
        'title.txt': utf8.encode('Memes'),
        'author.txt': utf8.encode('me'),
        'tray.png': png(1),
        '01.webp': png(2),
        '02.png': png(3),
        'notes.txt': utf8.encode('x'),
      }),
    );
    expect(pack.title, 'Memes');
    expect(pack.stickers, hasLength(2));
  });

  test('a WhatsApp sample pack is read from contents.json', () async {
    final contents = {
      'sticker_packs': [
        {
          'name': 'Cats',
          'tray_image_file': 'icon.png',
          'stickers': [
            {'image_file': 'a.png'},
            {'image_file': 'b.png'},
          ],
        },
      ],
    };
    final pack = await StickerPack.read(
      zip({'1/contents.json': utf8.encode(jsonEncode(contents)), '1/icon.png': png(1), '1/a.png': png(2), '1/b.png': png(3), '1/c.png': png(4)}),
    );
    expect(pack.title, 'Cats');
    expect(pack.stickers, hasLength(2));
  });

  test('a file that is not a sticker pack is refused', () async {
    await expectLater(StickerPack.read(Uint8List.fromList(utf8.encode('not a zip'))), throwsA(isA<StickerFailure>()));
    await expectLater(StickerPack.read(zip({'readme.txt': utf8.encode('hi')})), throwsA(isA<StickerFailure>()));
  });

  test('frames from a video become one animated sticker that fits the size limit', () async {
    final frames = [
      for (var shade = 0; shade < 30; shade++) img.encodeJpg(img.Image(width: 320, height: 180)..clear(img.ColorRgb8(shade * 8, 40, 200 - shade * 6))),
    ];
    final sticker = await VideoSticker.encode(frames);
    expect(sticker, isNotNull);
    expect(sticker!.length, lessThanOrEqualTo(StickerLibrary.maxAnimatedBytes));
    final decoded = img.decodeGif(sticker)!;
    expect(decoded.numFrames, 30);
    final prepared = await StickerLibrary.prepare(sticker);
    expect(prepared.mime, 'image/gif');
  });

  test('a long busy clip is cut down until it fits', () async {
    final noise = [
      for (var index = 0; index < 60; index++)
        img.encodePng(
          img.Image(width: 320, height: 320)
            ..forEach((pixel) => pixel.setRgb((pixel.x * 7 + index * 13) % 256, (pixel.y * 11 + index * 5) % 256, (pixel.x * pixel.y + index) % 256)),
        ),
    ];
    final sticker = await VideoSticker.encode(noise, limit: 400 << 10);
    expect(sticker, isNotNull);
    expect(sticker!.length, lessThanOrEqualTo(400 << 10));
  });
}
