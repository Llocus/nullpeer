@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/core/image/native_jpeg.dart';

void main() {
  test('the browser turns raw pixels into a JPEG of the same size and colour', () async {
    const width = 320;
    const height = 200;
    final rgba = Uint8List(width * height * 4);
    for (var index = 0; index < rgba.length; index += 4) {
      rgba[index] = 250;
      rgba[index + 3] = 255;
    }
    final jpeg = await const NativeJpeg().encode(rgba, width, height, 80);
    expect(jpeg, isNotNull);
    final back = img.decodeJpg(jpeg!)!;
    expect((back.width, back.height), (width, height));
    expect(back.getPixel(10, 10).r, greaterThan(230));
    expect(back.getPixel(10, 10).g, lessThan(25));
  });
}
