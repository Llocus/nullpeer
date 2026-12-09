import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/media/services/local_media_http_server.dart';

class _FakeSource implements MediaSource {
  final Uint8List data;
  _FakeSource(this.data);

  @override
  Future<int?> size() async => data.length;

  @override
  Future<void> ensure(int start, int end) async {}

  @override
  Future<Uint8List?> read(int start, int end) async {
    if (start < 0 || end > data.length || start >= end) return null;
    return data.sublist(start, end);
  }
}

void main() {
  late LocalMediaHttpServer server;

  setUp(() async {
    server = LocalMediaHttpServer.instance;
    server.bytesServed = 0;
  });

  tearDown(() async {
    await server.dispose();
  });

  group('LocalMediaHttpServer', () {
    test('url returns a valid URL with token and extension', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3, 4, 5]));
      final url = await server.url('key1', source, name: 'video.mp4');
      expect(url, startsWith('http://127.0.0.1:'));
      expect(url, contains('/m/'));
      expect(url, endsWith('.mp4'));
    });

    test('same key returns same URL', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3]));
      final url1 = await server.url('key1', source, name: 'video.mp4');
      final url2 = await server.url('key1', source, name: 'video.mp4');
      expect(url1, url2);
    });

    test('different keys return different URLs', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3]));
      final url1 = await server.url('key1', source, name: 'video.mp4');
      final url2 = await server.url('key2', source, name: 'audio.mp3');
      expect(url1, isNot(url2));
    });

    test('full GET returns all bytes', () async {
      final data = Uint8List.fromList([10, 20, 30, 40, 50]);
      final source = _FakeSource(data);
      final url = await server.url('key1', source, name: 'data.bin');

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      expect(resp.statusCode, 200);
      final body = await resp.fold<Uint8List>(Uint8List(0), (list, chunk) => Uint8List.fromList([...list, ...chunk]));
      expect(body, data);
      expect(server.bytesServed, 5);
      client.close(force: true);
    });

    test('range GET returns partial content', () async {
      final data = Uint8List.fromList([10, 20, 30, 40, 50]);
      final source = _FakeSource(data);
      final url = await server.url('key1', source, name: 'data.bin');

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=1-3');
      final resp = await req.close();
      expect(resp.statusCode, 206);
      expect(resp.headers.value(HttpHeaders.contentRangeHeader), 'bytes 1-3/5');
      final body = await resp.fold<Uint8List>(Uint8List(0), (list, chunk) => Uint8List.fromList([...list, ...chunk]));
      expect(body, Uint8List.fromList([20, 30, 40]));
      client.close(force: true);
    });

    test('invalid range returns 416', () async {
      final data = Uint8List.fromList([10, 20, 30]);
      final source = _FakeSource(data);
      final url = await server.url('key1', source, name: 'data.bin');

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=10-20');
      final resp = await req.close();
      expect(resp.statusCode, 416);
      client.close(force: true);
    });

    test('unknown token returns 404', () async {
      final url = await server.url('key1', _FakeSource(Uint8List(3)), name: 'a.bin');
      final badUrl = url.replaceFirst(RegExp(r'[0-9a-f]{32}'), '00000000000000000000000000000000');
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(badUrl));
      final resp = await req.close();
      expect(resp.statusCode, 404);
      client.close(force: true);
    });

    test('content type is set correctly', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3]));
      final url = await server.url('key1', source, name: 'video.mp4');

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      expect(resp.headers.contentType?.mimeType, 'video/mp4');
      client.close(force: true);
    });

    test('audio content type', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3]));
      final url = await server.url('key1', source, name: 'song.mp3');

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      expect(resp.headers.contentType?.mimeType, 'audio/mpeg');
      client.close(force: true);
    });

    test('activeResponses tracks in-flight requests', () async {
      final source = _FakeSource(Uint8List.fromList([1, 2, 3]));
      final url = await server.url('key1', source, name: 'data.bin');
      expect(server.activeResponses, 0);

      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      await resp.drain();
      expect(server.activeResponses, 0);
      client.close(force: true);
    });
  });
}
