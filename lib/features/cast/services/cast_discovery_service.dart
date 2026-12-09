import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/cast_device.dart';

const String _avTransportServiceType = 'urn:schemas-upnp-org:service:AVTransport:1';

({String name, Uri control})? parseUpnpDescription(String xml, Uri location) {
  String? tag(String source, String name) {
    final m = RegExp('<$name[^>]*>([^<]*)</$name>', caseSensitive: false).firstMatch(source);
    return m?.group(1)?.trim();
  }

  for (final block in RegExp(r'<service>(.*?)</service>', dotAll: true, caseSensitive: false).allMatches(xml)) {
    final serviceXml = block.group(1)!;
    if (tag(serviceXml, 'serviceType') != _avTransportServiceType) continue;
    final controlUrl = tag(serviceXml, 'controlURL');
    if (controlUrl == null || controlUrl.isEmpty) continue;
    final base = tag(xml, 'URLBase');
    final root = base != null && base.isNotEmpty ? (Uri.tryParse(base) ?? location) : location;
    final rawName = tag(xml, 'friendlyName') ?? 'TV';
    final name = _unescapeXml(rawName).trim();
    return (name: name.isEmpty ? 'TV' : name, control: root.resolve(controlUrl));
  }
  return null;
}

String _unescapeXml(String s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', "'").replaceAll('&amp;', '&');

String escapeXml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');

class CastDiscoveryService {
  static Future<List<CastDevice>> discoverDevices({
    Duration timeout = const Duration(seconds: 4),
    InternetAddress? multicastGroup,
    int multicastPort = 1900,
    Future<RawDatagramSocket> Function()? socketFactory,
    HttpClient Function()? clientFactory,
  }) async {
    final targetGroup = multicastGroup ?? InternetAddress('239.255.255.250');
    final discoveredLocations = <String, Uri>{};
    RawDatagramSocket? socket;

    try {
      if (socketFactory != null) {
        socket = await socketFactory();
      } else {
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      }

      final subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        final match = RegExp(r'^location:\s*(\S+)', multiLine: true, caseSensitive: false).firstMatch(text);
        final uri = match == null ? null : Uri.tryParse(match.group(1)!);
        if (uri != null && uri.scheme == 'http') {
          discoveredLocations.putIfAbsent(uri.toString(), () => uri);
        }
      });

      final mSearchQueries = [
        'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n',
        'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: urn:dial-multiscreen-org:service:dial:1\r\n\r\n',
      ];

      for (var round = 0; round < 2; round++) {
        for (final query in mSearchQueries) {
          final bytes = utf8.encode(query);
          socket.send(bytes, targetGroup, multicastPort);
        }
        await Future<void>.delayed(timeout ~/ 3);
      }
      await Future<void>.delayed(timeout ~/ 3);
      await subscription.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }

    final devices = <CastDevice>[];
    final seen = <String>{};

    for (final uri in discoveredLocations.values) {
      try {
        final client = clientFactory != null ? clientFactory() : (HttpClient()..connectionTimeout = const Duration(seconds: 3));
        try {
          final req = await client.getUrl(uri).timeout(const Duration(seconds: 3));
          final resp = await req.close().timeout(const Duration(seconds: 3));
          final xml = await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 3));
          final desc = parseUpnpDescription(xml, uri);
          if (desc != null) {
            final dedupeKey = '${uri.host}|${desc.control}';
            if (seen.add(dedupeKey)) {
              devices.add(
                CastDevice(id: dedupeKey, name: desc.name, address: InternetAddress(uri.host), controlUrl: desc.control, protocol: CastProtocol.upnpDlna),
              );
            }
          }
        } finally {
          client.close(force: true);
        }
      } catch (_) {}
    }

    return devices;
  }
}
