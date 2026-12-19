import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class NativeJpeg {
  const NativeJpeg();

  Future<Uint8List?> encode(Uint8List rgba, int width, int height, int quality) async {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) return null;
    try {
      final canvas = web.OffscreenCanvas(width, height);
      final context = canvas.getContext('2d') as web.OffscreenCanvasRenderingContext2D?;
      if (context == null) return null;
      final pixels = Uint8ClampedList.view(rgba.buffer, rgba.offsetInBytes, width * height * 4);
      context.putImageData(web.ImageData(pixels.toJS, width, height.toJS), 0, 0);
      final blob = await canvas.convertToBlob(web.ImageEncodeOptions(type: 'image/jpeg', quality: quality / 100)).toDart;
      if (blob.type != 'image/jpeg') return null;
      return (await blob.arrayBuffer().toDart).toDart.asUint8List();
    } on Object {
      return null;
    }
  }
}
