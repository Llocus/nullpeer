import 'dart:io';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

import 'temporary_file.dart';

class VideoSource {
  VideoSource._(this.controller, this._path);

  final VideoPlayerController controller;
  final String _path;

  static Future<VideoSource> open(Uint8List bytes, String name, String mime) async {
    final path = await writeTemporary(name, bytes, mime: mime);
    return VideoSource._(VideoPlayerController.file(File(path)), path);
  }

  Future<void> dispose() async {
    await controller.dispose();
    await deleteTemporary(_path);
  }
}
