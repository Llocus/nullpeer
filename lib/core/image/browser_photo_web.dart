import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

typedef BrowserPhoto = ({int width, int height, Uint8List? bytes, String mime, int encodedWidth, int encodedHeight, String preview});

Future<BrowserPhoto?> browserShrink(
  Uint8List bytes, {
  required (int, int) Function(int width, int height)? target,
  required (int, int) Function(int width, int height) previewTarget,
  required int quality,
  required int previewQuality,
  required bool opaque,
}) async {
  web.ImageBitmap? source;
  try {
    source = await web.window.createImageBitmap(web.Blob([bytes.toJS].toJS)).toDart;
    final width = source.width;
    final height = source.height;
    if (width <= 0 || height <= 0) return null;
    final (previewWidth, previewHeight) = previewTarget(width, height);
    final preview = await _encode(source, previewWidth, previewHeight, previewQuality, opaque: false, flatten: true);
    if (preview == null) return null;
    Uint8List? encoded;
    var mime = 'image/jpeg';
    var (encodedWidth, encodedHeight) = (width, height);
    if (target != null) {
      (encodedWidth, encodedHeight) = target(width, height);
      final result = await _encode(source, encodedWidth, encodedHeight, quality, opaque: opaque, flatten: false);
      if (result == null) return null;
      encoded = result.$1;
      mime = result.$2;
    }
    return (
      width: width,
      height: height,
      bytes: encoded,
      mime: mime,
      encodedWidth: encodedWidth,
      encodedHeight: encodedHeight,
      preview: base64Encode(preview.$1),
    );
  } on Object {
    return null;
  } finally {
    source?.close();
  }
}

Future<(Uint8List, String)?> _encode(web.ImageBitmap source, int width, int height, int quality, {required bool opaque, required bool flatten}) async {
  final canvas = web.OffscreenCanvas(width, height);
  final context = canvas.getContext('2d') as web.OffscreenCanvasRenderingContext2D?;
  if (context == null) return null;
  context.imageSmoothingEnabled = true;
  context.imageSmoothingQuality = 'high';
  var transparent = false;
  if (!opaque && !flatten) {
    context.drawImage(source, 0, 0, width, height);
    final alpha = context.getImageData(0, 0, width, height).data.toDart;
    for (var index = 3; index < alpha.length; index += 4) {
      if (alpha[index] != 255) {
        transparent = true;
        break;
      }
    }
    if (!transparent) context.clearRect(0, 0, width, height);
  }
  if (!transparent) {
    context.fillStyle = '#ffffff'.toJS;
    context.fillRect(0, 0, width, height);
    context.drawImage(source, 0, 0, width, height);
  }
  final type = transparent ? 'image/png' : 'image/jpeg';
  final blob = await canvas.convertToBlob(web.ImageEncodeOptions(type: type, quality: quality / 100)).toDart;
  if (blob.type != type) return null;
  return ((await blob.arrayBuffer().toDart).toDart.asUint8List(), type);
}
