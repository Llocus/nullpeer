import 'dart:io';
import 'dart:typed_data';

import '../../media/services/local_media_http_server.dart';
import 'media_service.dart';

const canStreamMedia = true;

class _StreamedSource implements MediaSource {
  _StreamedSource(this._media);

  final StreamedMedia _media;

  @override
  Future<int?> size() async => _media.size;

  @override
  Future<void> ensure(int start, int end) async {
    try {
      await _media.ensure(start, end);
    } on MediaException {
      return;
    }
  }

  @override
  Future<Uint8List?> read(int start, int end) => _media.read(start, end);
}

class _MemorySource implements MediaSource {
  _MemorySource(this._bytes);

  final Uint8List _bytes;

  @override
  Future<int?> size() async => _bytes.length;

  @override
  Future<void> ensure(int start, int end) async {}

  @override
  Future<Uint8List?> read(int start, int end) async => start < 0 || end > _bytes.length || end <= start ? null : Uint8List.sublistView(_bytes, start, end);
}

Future<String?> bytesUrl(String key, Uint8List bytes, String name, String mime) => LocalMediaHttpServer.instance.url(key, _MemorySource(bytes), name: name);

Future<void> releaseUrl(String url) async {}

Future<String?> streamUrl(StreamedMedia media) =>
    LocalMediaHttpServer.instance.url(media.attachment.blobId, _StreamedSource(media), name: media.attachment.name);

Future<bool> openInSystemPlayer(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'http' || uri.host != '127.0.0.1') return false;
  final command = Platform.isLinux
      ? 'xdg-open'
      : Platform.isWindows
      ? 'explorer'
      : Platform.isMacOS
      ? 'open'
      : null;
  if (command == null) return false;
  try {
    await Process.start(command, [uri.toString()], mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  }
}
