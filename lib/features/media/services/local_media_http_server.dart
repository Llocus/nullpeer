import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

abstract class MediaSource {
  Future<int?> size();

  Future<void> ensure(int start, int end);

  Future<Uint8List?> read(int start, int end);
}

class LocalMediaHttpServer {
  LocalMediaHttpServer._();

  static final LocalMediaHttpServer instance = LocalMediaHttpServer._();

  HttpServer? _server;
  Future<HttpServer>? _starting;
  final Map<String, _Entry> _entries = {};
  final Random _rng = Random.secure();

  int bytesServed = 0;

  int activeResponses = 0;

  Future<String> url(String key, MediaSource source, {required String name}) async {
    final server = await _ensureServer();
    final existing = _entries.entries.where((e) => e.value.key == key).firstOrNull;
    final token = existing?.key ?? List.generate(16, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    _entries[token] = _Entry(key, source, name);
    if (_entries.length > 32) _entries.remove(_entries.keys.first);
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : 'bin';
    return 'http://127.0.0.1:${server.port}/m/$token.${ext.replaceAll(RegExp(r'[^a-z0-9]'), '')}';
  }

  Future<void> dispose() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _starting = null;
    _entries.clear();
  }

  Future<HttpServer> _ensureServer() async {
    final current = _server;
    if (current != null) {
      if (await _responds(current)) return current;
      try {
        await current.close(force: true);
      } catch (_) {}
      _server = null;
      _starting = null;
    }
    return _starting ??= HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((s) {
      _server = s;
      s.listen(
        _handle,
        onError: (_) {},
        onDone: () {
          if (identical(_server, s)) {
            _server = null;
            _starting = null;
          }
        },
      );
      return s;
    });
  }

  Future<bool> _responds(HttpServer s) async {
    try {
      final c = await Socket.connect(InternetAddress.loopbackIPv4, s.port, timeout: const Duration(seconds: 2));
      c.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static const _mimeTypes = {
    'mp4': 'video/mp4',
    'm4v': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
    'mkv': 'video/x-matroska',
    'avi': 'video/x-msvideo',
    'mp3': 'audio/mpeg',
    'ogg': 'audio/ogg',
    'opus': 'audio/ogg',
    'm4a': 'audio/mp4',
    'aac': 'audio/aac',
    'wav': 'audio/wav',
    'flac': 'audio/flac',
  };

  static const int _blockSize = 256 * 1024;

  Future<void> _handle(HttpRequest req) async {
    final resp = req.response;
    resp.persistentConnection = false;
    activeResponses++;
    try {
      final m = RegExp(r'^/m/([0-9a-f]{32})(\.[a-z0-9]*)?$').firstMatch(req.uri.path);
      final entry = m == null ? null : _entries[m.group(1)];
      if (entry == null || (req.method != 'GET' && req.method != 'HEAD')) {
        resp.statusCode = HttpStatus.notFound;
        await resp.close();
        return;
      }
      final total = await entry.source.size();
      if (total == null || total <= 0) {
        resp.statusCode = HttpStatus.serviceUnavailable;
        await resp.close();
        return;
      }
      var start = 0, end = total - 1;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      var partial = false;
      if (range != null) {
        final r = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
        if (r == null) {
          resp.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          resp.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
          await resp.close();
          return;
        }
        final a = r.group(1)!, b = r.group(2)!;
        if (a.isEmpty && b.isNotEmpty) {
          start = max(0, total - int.parse(b));
        } else if (a.isNotEmpty) {
          start = int.parse(a);
          if (b.isNotEmpty) end = min(total - 1, int.parse(b));
        }
        if (start > end || start >= total) {
          resp.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          resp.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
          await resp.close();
          return;
        }
        partial = true;
      }
      final ext = entry.name.contains('.') ? entry.name.split('.').last.toLowerCase() : '';
      resp.statusCode = partial ? HttpStatus.partialContent : HttpStatus.ok;
      resp.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      resp.headers.set(HttpHeaders.contentTypeHeader, _mimeTypes[ext] ?? 'application/octet-stream');
      resp.headers.set(HttpHeaders.contentLengthHeader, '${end - start + 1}');
      if (partial) {
        resp.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      }
      if (req.method == 'HEAD') {
        await resp.close();
        return;
      }
      await entry.source.ensure(start, end + 1);
      var offset = start;
      while (offset <= end) {
        final chunkEnd = min(offset + _blockSize - 1, end);
        final data = await entry.source.read(offset, chunkEnd + 1);
        if (data == null) break;
        resp.add(data);
        bytesServed += data.length;
        offset = chunkEnd + 1;
      }
      await resp.close();
    } finally {
      activeResponses--;
    }
  }
}

class _Entry {
  final String key;
  final MediaSource source;
  final String name;
  _Entry(this.key, this.source, this.name);
}
