import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../audio/media_effects.dart';
import '../files/temporary_file.dart';

const _channel = MethodChannel('nullpeer/media');

Future<bool> videoFramesAvailable() async {
  if (Platform.isAndroid) return true;
  return mediaEffectsAvailable();
}

Future<int?> videoDurationMs(String path) async {
  if (Platform.isAndroid) {
    final info = await _channel.invokeMapMethod<String, Object?>('probe', {'path': path, 'side': 16, 'limit': 4096});
    final duration = info?['durationMs'];
    return duration is int && duration > 0 ? duration : null;
  }
  if (!await mediaEffectsAvailable()) return null;
  final result = await Process.run('ffmpeg', ['-hide_banner', '-i', path]);
  final match = RegExp(r'Duration: (\d+):(\d+):(\d+)\.(\d+)').firstMatch('${result.stderr}');
  if (match == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2)!);
  final seconds = int.parse(match.group(3)!);
  final fraction = match.group(4)!.padRight(3, '0').substring(0, 3);
  return ((hours * 60 + minutes) * 60 + seconds) * 1000 + int.parse(fraction);
}

Future<List<Uint8List>> videoFrames(String path, {required int startMs, required int lengthMs, required int fps, required int side}) async {
  if (Platform.isAndroid) {
    final frames = await _channel.invokeListMethod<Object?>('frames', {'path': path, 'startMs': startMs, 'lengthMs': lengthMs, 'fps': fps, 'side': side});
    return [
      for (final frame in frames ?? const [])
        if (frame is Uint8List) frame,
    ];
  }
  if (!await mediaEffectsAvailable()) return const [];
  final folder = await temporaryPath('frames-${DateTime.now().microsecondsSinceEpoch}');
  final directory = await Directory(folder).create(recursive: true);
  try {
    final result = await Process.run('ffmpeg', [
      '-hide_banner',
      '-loglevel',
      'error',
      '-ss',
      (startMs / 1000).toStringAsFixed(3),
      '-t',
      (lengthMs / 1000).toStringAsFixed(3),
      '-i',
      path,
      '-an',
      '-vf',
      'fps=$fps,scale=$side:$side:force_original_aspect_ratio=decrease',
      '-frames:v',
      '180',
      p.join(directory.path, 'frame_%04d.png'),
    ]);
    if (result.exitCode != 0) return const [];
    final files = (await directory.list().where((entity) => entity is File && entity.path.endsWith('.png')).toList()).cast<File>()
      ..sort((a, b) => a.path.compareTo(b.path));
    return [for (final file in files) await file.readAsBytes()];
  } finally {
    await directory.delete(recursive: true);
  }
}
