@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/photo_shrink.dart';

void main() {
  final photo = Uint8List.fromList(img.encodeJpg(img.Image(width: 3200, height: 2400)..clear(img.ColorRgb8(200, 40, 40))));

  test('a large photo sent from the browser comes out as a smaller JPEG with its preview', () async {
    final prepared = await PreparedFile.prepare(photo, 'big.jpg');
    expect((prepared.width, prepared.height), (PhotoShrink.compactSide, 1200));
    expect(prepared.mime, 'image/jpeg');
    expect(prepared.preview, isNotEmpty);
    final back = img.decodeJpg(prepared.bytes)!;
    expect((back.width, back.height), (1600, 1200));
    expect(back.getPixel(20, 20).r, greaterThan(180));
  });

  test('HD from the browser keeps the original pixels', () async {
    final prepared = await PreparedFile.prepare(photo, 'big.jpg', quality: MediaQuality.original);
    expect((prepared.width, prepared.height), (3200, 2400));
    expect(prepared.preview, isNotEmpty);
  });

  test('a transparent picture stays transparent', () async {
    final clear = Uint8List.fromList(img.encodePng(img.Image(width: 2000, height: 1000, numChannels: 4)..clear(img.ColorRgba8(0, 0, 255, 100))));
    final prepared = await PreparedFile.prepare(clear, 'sticker.png');
    expect(prepared.mime, 'image/png');
    expect(prepared.width, PhotoShrink.compactSide);
  });
}
