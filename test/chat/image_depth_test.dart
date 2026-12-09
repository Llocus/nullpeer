import 'dart:typed_data';

import 'package:nullpeer/features/chat/services/image_depth.dart';
import 'package:nullpeer/features/chat/services/sticker_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List widePng() {
  final image = img.Image(width: 40, height: 30, format: img.Format.uint16, numChannels: 4);
  for (final pixel in image) {
    pixel.setRgba(65535, 0, 32896, 65535);
  }
  return img.encodePng(image);
}

void main() {
  test('16-bit PNGs are turned into 8-bit ones for display and keep their colors', () async {
    final wide = widePng();
    expect(ImageDepth.isWidePng(wide), isTrue);
    final shown = await ImageDepth.forDisplay(wide);
    expect(ImageDepth.isWidePng(shown), isFalse);
    final decoded = img.decodePng(shown)!;
    expect(decoded.format, img.Format.uint8);
    final pixel = decoded.getPixel(5, 5);
    expect([pixel.r, pixel.g, pixel.b, pixel.a], [255, 0, 128, 255]);

    final narrow = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
    expect(identical(await ImageDepth.forDisplay(narrow), narrow), isTrue);
  });

  test('a sticker made from a 16-bit image is saved with 8 bits per channel', () async {
    final prepared = await StickerLibrary.prepare(widePng());
    expect(prepared.mime, 'image/png');
    expect(ImageDepth.isWidePng(prepared.bytes), isFalse);
    expect(img.decodePng(prepared.bytes)!.format, img.Format.uint8);
  });
}
