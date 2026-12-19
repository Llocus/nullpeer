import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../files/temporary_file.dart';
import 'mpv_encoder.dart';

class VideoShrink {
  const VideoShrink();

  static const _channel = MethodChannel('nullpeer/media');
  static const shortSide = 720;
  static const bitrate = 1600000;
  static const audioBitrate = 96000;
  static const minimumBytes = 3 << 20;
  static const keepRatio = 0.85;
  static const _poll = Duration(milliseconds: 300);

  static bool get _native => !Platform.isLinux;

  Future<String?> compress(String input, {void Function(double progress)? onProgress, Future<void>? cancel}) async {
    final source = File(input);
    if (input.isEmpty || !await source.exists()) return null;
    final size = await source.length();
    if (size < minimumBytes) return null;
    final output = await temporaryPath('compact-${DateTime.now().microsecondsSinceEpoch}.mp4');
    final done = _native
        ? await _compressNative(input, output, onProgress, cancel)
        : await const MpvEncoder().compress(
            input,
            output,
            shortSide: shortSide,
            bitrate: bitrate,
            audioBitrate: audioBitrate,
            onProgress: onProgress,
            cancel: cancel,
          );
    final file = File(output);
    if (!done || !await file.exists() || await file.length() == 0 || await file.length() >= size * keepRatio) {
      await deleteTemporary(output);
      return null;
    }
    onProgress?.call(1);
    return output;
  }

  Future<bool> _compressNative(String input, String output, void Function(double progress)? onProgress, Future<void>? cancel) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    var finished = false;
    unawaited(
      cancel?.then((_) {
        if (!finished) _channel.invokeMethod<void>('compressCancel', {'id': id}).ignore();
      }),
    );
    final timer = onProgress == null
        ? null
        : Timer.periodic(_poll, (_) async {
            if (finished) return;
            try {
              final value = await _channel.invokeMethod<double>('compressProgress', {'id': id});
              if (value != null && !finished) onProgress(value.clamp(0, 1).toDouble());
            } on PlatformException {
              return;
            } on MissingPluginException {
              return;
            }
          });
    try {
      return await _channel.invokeMethod<bool>('compress', {'id': id, 'input': input, 'output': output, 'side': shortSide, 'bitrate': bitrate}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } finally {
      finished = true;
      timer?.cancel();
    }
  }

  Future<Map<String, Object?>?> probe(String path, {required int side, required int limit}) async {
    if (_native) {
      try {
        return await _channel.invokeMapMethod<String, Object?>('probe', {'path': path, 'side': side, 'limit': limit});
      } on PlatformException {
        return null;
      } on MissingPluginException {
        return null;
      }
    }
    final info = await const MpvEncoder().probe(path, side: side, limit: limit, scratch: await temporaryPath('probe-${DateTime.now().microsecondsSinceEpoch}'));
    if (info == null) return null;
    return {'durationMs': info.durationMs, 'width': info.width, 'height': info.height, 'jpeg': ?info.jpeg};
  }
}
