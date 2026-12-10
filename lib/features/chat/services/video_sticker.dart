import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'sticker_library.dart';

class VideoSticker {
  VideoSticker._();

  static const maxLengthMs = 6000;
  static const fps = 10;
  static const side = 320;

  static Future<Uint8List?> encode(List<Uint8List> frames, {int fps = fps, int limit = StickerLibrary.maxAnimatedBytes}) =>
      compute(_encode, (frames, fps, limit));

  static Uint8List? _encode((List<Uint8List>, int, int) input) {
    final (raw, fps, limit) = input;
    var frames = [for (final bytes in raw) ?img.decodeImage(bytes)];
    if (frames.isEmpty) return null;
    var delay = (1000 / fps).round();
    for (var attempt = 0; attempt < 6; attempt++) {
      final animation = img.Image.from(frames.first)..frameDuration = delay;
      animation.frames
        ..clear()
        ..add(animation);
      for (final frame in frames.skip(1)) {
        animation.addFrame(img.Image.from(frame)..frameDuration = delay);
      }
      animation.loopCount = 0;
      final encoded = img.encodeGif(animation, samplingFactor: 20);
      if (encoded.length <= limit) return encoded;
      if (attempt.isEven && frames.length > 8) {
        frames = [for (var index = 0; index < frames.length; index += 2) frames[index]];
        delay *= 2;
      } else {
        frames = [
          for (final frame in frames) img.copyResize(frame, width: (frame.width * 0.75).round().clamp(32, side), interpolation: img.Interpolation.average),
        ];
      }
    }
    return null;
  }
}
