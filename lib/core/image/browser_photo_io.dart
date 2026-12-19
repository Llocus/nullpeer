import 'dart:typed_data';

typedef BrowserPhoto = ({int width, int height, Uint8List? bytes, String mime, int encodedWidth, int encodedHeight, String preview});

Future<BrowserPhoto?> browserShrink(
  Uint8List bytes, {
  required (int, int) Function(int width, int height)? target,
  required (int, int) Function(int width, int height) previewTarget,
  required int quality,
  required int previewQuality,
  required bool opaque,
}) async => null;
