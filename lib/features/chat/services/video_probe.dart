import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class VideoDetails {
  const VideoDetails({required this.durationMs, required this.width, required this.height, required this.preview});

  final int durationMs;
  final int width;
  final int height;
  final String preview;

  static const maxPreviewBytes = 24000;
  static final _jpegStart = [0xFF, 0xD8, 0xFF];

  static VideoDetails? fromMap(Object? raw) {
    if (raw is! Map) return null;
    int number(Object? value) => value is num && value >= 0 && value < 1 << 31 ? value.toInt() : 0;
    final jpeg = raw['jpeg'];
    final valid = jpeg is Uint8List && jpeg.length <= maxPreviewBytes && jpeg.length > 3 && listEquals(jpeg.sublist(0, 3), _jpegStart);
    return VideoDetails(
      durationMs: number(raw['durationMs']),
      width: number(raw['width']),
      height: number(raw['height']),
      preview: valid ? base64Encode(jpeg) : '',
    );
  }
}

class VideoProbe {
  const VideoProbe();

  static const _channel = MethodChannel('nullpeer/media');
  static const thumbnailSide = 320;

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<VideoDetails?> probe(String path) async {
    if (!supported || path.isEmpty) return null;
    try {
      return VideoDetails.fromMap(await _channel.invokeMethod<Object?>('probe', {'path': path, 'side': thumbnailSide, 'limit': VideoDetails.maxPreviewBytes}));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
