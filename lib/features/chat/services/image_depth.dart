import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class ImageDepth {
  static img.Image narrow(img.Image image) => image.format == img.Format.uint8 ? image : image.convert(format: img.Format.uint8);

  static bool isWidePng(Uint8List bytes) =>
      bytes.length > 25 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[12] == 0x49 &&
      bytes[13] == 0x48 &&
      bytes[14] == 0x44 &&
      bytes[15] == 0x52 &&
      bytes[24] == 16;

  static Future<Uint8List> forDisplay(Uint8List bytes) async => isWidePng(bytes) ? compute(_reencode, bytes) : bytes;

  static Uint8List _reencode(Uint8List bytes) {
    final decoded = img.decodePng(bytes);
    if (decoded == null) return bytes;
    return img.encodePng(narrow(decoded), level: 1);
  }
}
