import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../media/services/local_media_http_server.dart';

class FileMediaSource implements MediaSource {
  final File file;
  FileMediaSource(this.file);

  @override
  Future<int?> size() => file.length();

  @override
  Future<void> ensure(int start, int end) async {}

  @override
  Future<Uint8List?> read(int start, int end) async {
    final raf = await file.open();
    try {
      await raf.setPosition(start);
      return await raf.read(end - start);
    } finally {
      await raf.close();
    }
  }
}

class MemoryMediaSource implements MediaSource {
  final Uint8List bytes;
  MemoryMediaSource(this.bytes);

  @override
  Future<int?> size() async => bytes.length;

  @override
  Future<void> ensure(int start, int end) async {}

  @override
  Future<Uint8List?> read(int start, int end) async => start < 0 || end > bytes.length || end <= start ? null : Uint8List.sublistView(bytes, start, end);
}

String castMimeType(String filename) {
  final ext = filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'mp4' || 'm4v' => 'video/mp4',
    'mkv' => 'video/x-matroska',
    'webm' => 'video/webm',
    'avi' => 'video/x-msvideo',
    'mov' => 'video/quicktime',
    'mp3' => 'audio/mpeg',
    'm4a' || 'aac' => 'audio/mp4',
    'ogg' || 'opus' => 'audio/ogg',
    'wav' => 'audio/wav',
    'flac' => 'audio/flac',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    _ => 'application/octet-stream',
  };
}

String upnpClassForMime(String mime) {
  if (mime.startsWith('video/')) return 'object.item.videoItem';
  if (mime.startsWith('audio/')) return 'object.item.audioItem.musicTrack';
  if (mime.startsWith('image/')) return 'object.item.imageItem.photo';
  return 'object.item';
}

class CastMediaServer {
  final MediaSource source;
  final String filename;
  final String mimeType;
  final String allowedPeerAddress;

  HttpServer? _server;
  final String _token = List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  int bytesServed = 0;
  static const int _chunkSize = 64 * 1024;

  CastMediaServer({required this.source, required this.filename, required this.mimeType, required this.allowedPeerAddress});

  factory CastMediaServer.fromFile({required File file, required String filename, required String mimeType, required String allowedPeerAddress}) =>
      CastMediaServer(source: FileMediaSource(file), filename: filename, mimeType: mimeType, allowedPeerAddress: allowedPeerAddress);

  bool get isActive => _server != null;
  int? get port => _server?.port;

  Future<Uri> start(String localIpAddress, {HttpServer? serverOverride}) async {
    final server = serverOverride ?? await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    unawaited(server.forEach(_handleRequest));

    final safeName = filename.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return Uri(scheme: 'http', host: localIpAddress, port: server.port, pathSegments: [_token, safeName.isEmpty ? 'media' : safeName]);
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final resp = req.response;
    var clientDisconnected = false;
    unawaited(resp.done.then((_) => clientDisconnected = true, onError: (_) => clientDisconnected = true));

    try {
      final remoteIp = req.connectionInfo?.remoteAddress.address;
      if (remoteIp != allowedPeerAddress && remoteIp != '127.0.0.1') {
        resp.statusCode = HttpStatus.forbidden;
        await resp.close();
        return;
      }

      if (req.uri.pathSegments.isEmpty || req.uri.pathSegments.first != _token || (req.method != 'GET' && req.method != 'HEAD')) {
        resp.statusCode = HttpStatus.notFound;
        await resp.close();
        return;
      }

      final total = await source.size();
      if (total == null || total <= 0) {
        resp.statusCode = HttpStatus.serviceUnavailable;
        await resp.close();
        return;
      }

      var start = 0;
      var end = total - 1;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      var isPartial = false;

      if (rangeHeader != null) {
        final match = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(rangeHeader);
        if (match != null) {
          final a = match.group(1)!;
          final b = match.group(2)!;
          if (a.isEmpty && b.isNotEmpty) {
            start = max(0, total - int.parse(b));
          } else if (a.isNotEmpty) {
            start = int.parse(a);
            if (b.isNotEmpty) end = min(int.parse(b), total - 1);
          }
          if (start > end || start >= total) {
            resp.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            resp.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
            await resp.close();
            return;
          }
          isPartial = true;
        }
      }

      resp.statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      resp.headers
        ..set(HttpHeaders.contentTypeHeader, mimeType)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set(HttpHeaders.contentLengthHeader, '${end - start + 1}')
        ..set('transferMode.dlna.org', 'Streaming')
        ..set('contentFeatures.dlna.org', 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000');

      if (isPartial) {
        resp.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }

      if (req.method == 'GET') {
        var offset = start;
        while (offset <= end && !clientDisconnected) {
          final chunkEnd = min(offset + _chunkSize, end + 1);
          await source.ensure(offset, chunkEnd);
          if (clientDisconnected) break;

          final bytes = await source.read(offset, chunkEnd);
          if (bytes == null || bytes.length != chunkEnd - offset) break;

          resp.add(bytes);
          bytesServed += bytes.length;
          await resp.flush();
          offset = chunkEnd;
        }
      }
    } catch (_) {
    } finally {
      try {
        await resp.close();
      } catch (_) {}
    }
  }

  static Future<String?> findLocalAddressFor(InternetAddress target) async {
    final parts = target.address.split('.');
    final prefix = parts.length == 4 ? parts.take(3).join('.') : '';
    String? fallbackLocal;

    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (addr.isLoopback) continue;
          if (prefix.isNotEmpty && addr.address.startsWith('$prefix.')) {
            return addr.address;
          }
          fallbackLocal ??= addr.address;
        }
      }
    } catch (_) {}
    return fallbackLocal;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }
}
