import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/cast/models/cast_device.dart';
import 'package:nullpeer/features/cast/services/cast_discovery_service.dart';
import 'package:nullpeer/features/cast/services/cast_media_server.dart';
import 'package:nullpeer/features/cast/services/cast_service.dart';

void main() {
  group('UPnP XML parser', () {
    test('parses device description with AVTransport service', () {
      const xml = '''
<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>Living Room &amp; Den TV</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>/rc</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control/avt</controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';
      final desc = parseUpnpDescription(xml, Uri.parse('http://192.168.1.50:8080/desc.xml'));
      expect(desc, isNotNull);
      expect(desc!.name, 'Living Room & Den TV');
      expect(desc.control.toString(), 'http://192.168.1.50:8080/upnp/control/avt');
    });

    test('resolves controlURL against URLBase if present', () {
      const xml = '''
<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <URLBase>http://192.168.1.99:9000/</URLBase>
  <device>
    <friendlyName>Bedroom TV</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>avt_control</controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';
      final desc = parseUpnpDescription(xml, Uri.parse('http://192.168.1.99:1234/desc.xml'));
      expect(desc, isNotNull);
      expect(desc!.name, 'Bedroom TV');
      expect(desc.control.toString(), 'http://192.168.1.99:9000/avt_control');
    });

    test('returns null if AVTransport service is not present', () {
      const xml = '''
<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>Router</friendlyName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>
        <controlURL>/wan</controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';
      final desc = parseUpnpDescription(xml, Uri.parse('http://192.168.1.1:80/desc.xml'));
      expect(desc, isNull);
    });
  });

  group('CastMediaServer', () {
    late CastMediaServer server;
    late Uri serverUri;
    final testData = Uint8List.fromList(List.generate(1024, (i) => i % 256));

    setUp(() async {
      server = CastMediaServer(source: MemoryMediaSource(testData), filename: 'video.mp4', mimeType: 'video/mp4', allowedPeerAddress: '127.0.0.1');
      serverUri = await server.start('127.0.0.1');
    });

    tearDown(() async {
      await server.stop();
    });

    test('serves full content with 200 OK and DLNA headers', () async {
      final client = HttpClient();
      final req = await client.getUrl(serverUri);
      final resp = await req.close();

      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.value(HttpHeaders.contentTypeHeader), 'video/mp4');
      expect(resp.headers.value('transfermode.dlna.org'), 'Streaming');
      expect(resp.headers.value(HttpHeaders.contentLengthHeader), '1024');

      final received = await resp.fold<List<int>>([], (buf, data) => buf..addAll(data));
      expect(received, testData);
      expect(server.bytesServed, 1024);
      client.close(force: true);
    });

    test('serves byte range with 206 Partial Content', () async {
      final client = HttpClient();
      final req = await client.getUrl(serverUri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
      final resp = await req.close();

      expect(resp.statusCode, HttpStatus.partialContent);
      expect(resp.headers.value(HttpHeaders.contentRangeHeader), 'bytes 100-199/1024');
      expect(resp.headers.value(HttpHeaders.contentLengthHeader), '100');

      final received = await resp.fold<List<int>>([], (buf, data) => buf..addAll(data));
      expect(received, testData.sublist(100, 200));
      client.close(force: true);
    });

    test('rejects request with wrong token with 404', () async {
      final client = HttpClient();
      final badUri = serverUri.replace(pathSegments: ['wrong_token', 'video.mp4']);
      final req = await client.getUrl(badUri);
      final resp = await req.close();

      expect(resp.statusCode, HttpStatus.notFound);
      client.close(force: true);
    });
  });

  group('CastSession & CastService', () {
    test('session starts, changes state, and cleans up on stop', () async {
      final device = CastDevice(id: 'test_tv_1', name: 'Test TV', address: InternetAddress('127.0.0.1'), controlUrl: Uri.parse('http://127.0.0.1:9/control'));

      final session = CastSession(
        device: device,
        source: MemoryMediaSource(Uint8List(512)),
        filename: 'sample.mp4',
        title: 'Sample Video',
        localAddressResolver: (_) => '127.0.0.1',
      );

      expect(CastService.activeSessions, contains(session));

      await session.stop();

      expect(session.state.value, CastState.stopped);
      expect(CastService.activeSessions, isNot(contains(session)));
    });

    test('CastService.stopAll stops all active sessions', () async {
      final device = CastDevice(
        id: 'test_tv_2',
        name: 'Another TV',
        address: InternetAddress('127.0.0.1'),
        controlUrl: Uri.parse('http://127.0.0.1:9/control'),
      );

      final s1 = CastSession(device: device, source: MemoryMediaSource(Uint8List(10)), filename: 'a.mp4', title: 'Video A');
      final s2 = CastSession(device: device, source: MemoryMediaSource(Uint8List(20)), filename: 'b.mp4', title: 'Video B');

      expect(CastService.activeSessions.length, 2);

      await CastService.stopAll();

      expect(CastService.activeSessions, isEmpty);
      expect(s1.state.value, CastState.stopped);
      expect(s2.state.value, CastState.stopped);
    });
  });
}
