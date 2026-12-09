import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/server.dart';

String? encodeServerPhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final side = decoded.width < decoded.height ? decoded.width : decoded.height;
  final square = img.copyCrop(decoded, x: (decoded.width - side) ~/ 2, y: (decoded.height - side) ~/ 2, width: side, height: side);
  for (final (size, quality) in const [(128, 78), (112, 65), (96, 55)]) {
    final resized = img.copyResize(square, width: size, height: size, interpolation: img.Interpolation.average);
    final encoded = base64Encode(img.encodeJpg(resized, quality: quality));
    if (encoded.length <= ServerPost.maxPhoto) return encoded;
  }
  return null;
}

String? encodeServerBanner(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  const targetRatio = 3.0;
  final currentRatio = decoded.width / decoded.height;
  final int cropW;
  final int cropH;
  if (currentRatio > targetRatio) {
    cropH = decoded.height;
    cropW = (decoded.height * targetRatio).round();
  } else {
    cropW = decoded.width;
    cropH = (decoded.width / targetRatio).round();
  }
  final cropped = img.copyCrop(decoded, x: (decoded.width - cropW) ~/ 2, y: (decoded.height - cropH) ~/ 2, width: cropW, height: cropH);
  for (final (width, height, quality) in const [(480, 160, 75), (360, 120, 65), (300, 100, 55)]) {
    final resized = img.copyResize(cropped, width: width, height: height, interpolation: img.Interpolation.average);
    final encoded = base64Encode(img.encodeJpg(resized, quality: quality));
    if (encoded.length <= 64 * 1024) return encoded;
  }
  return null;
}
