import 'dart:typed_data';

Future<bool> videoFramesAvailable() async => false;

Future<int?> videoDurationMs(String path) async => null;

Future<List<Uint8List>> videoFrames(String path, {required int startMs, required int lengthMs, required int fps, required int side}) async => const [];
