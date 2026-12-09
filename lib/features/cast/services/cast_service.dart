import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../media/services/local_media_http_server.dart';
import '../models/cast_device.dart';
import 'cast_discovery_service.dart';
import 'cast_media_server.dart';

class UpnpTransportClient {
  final Uri controlUrl;
  final HttpClient Function()? clientFactory;

  UpnpTransportClient(this.controlUrl, {this.clientFactory});

  static const String _serviceType = 'urn:schemas-upnp-org:service:AVTransport:1';

  Future<void> _sendAction(String actionName, String argumentsXml) async {
    final body =
        '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body>'
        '<u:$actionName xmlns:u="$_serviceType">'
        '<InstanceID>0</InstanceID>'
        '$argumentsXml'
        '</u:$actionName>'
        '</s:Body>'
        '</s:Envelope>';

    final client = clientFactory != null ? clientFactory!() : (HttpClient()..connectionTimeout = const Duration(seconds: 5));
    try {
      final req = await client.postUrl(controlUrl).timeout(const Duration(seconds: 5));
      req.headers
        ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
        ..set('SOAPACTION', '"$_serviceType#$actionName"');
      req.add(utf8.encode(body));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      await resp.drain<void>();
      if (resp.statusCode >= 300) {
        throw HttpException('TV rejected action "$actionName" (${resp.statusCode})', uri: controlUrl);
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> setMediaUri(Uri mediaUri, {required String title, required String mimeType}) {
    final upnpClass = upnpClassForMime(mimeType);
    final escapedTitle = escapeXml(title);
    final escapedUri = escapeXml(mediaUri.toString());

    final didlMetadata =
        '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        '<item id="0" parentID="-1" restricted="1">'
        '<dc:title>$escapedTitle</dc:title>'
        '<upnp:class>$upnpClass</upnp:class>'
        '<res protocolInfo="http-get:*:$mimeType:*">$escapedUri</res>'
        '</item>'
        '</DIDL-Lite>';

    final escapedDidl = escapeXml(didlMetadata);
    return _sendAction('SetAVTransportURI', '<CurrentURI>$escapedUri</CurrentURI><CurrentURIMetaData>$escapedDidl</CurrentURIMetaData>');
  }

  Future<void> play() => _sendAction('Play', '<Speed>1</Speed>');
  Future<void> pause() => _sendAction('Pause', '');
  Future<void> stop() => _sendAction('Stop', '');
}

class CastSession {
  final CastDevice device;
  final MediaSource source;
  final String filename;
  final String title;
  final ValueNotifier<CastState> state = ValueNotifier(CastState.connecting);

  String? errorMessage;
  CastMediaServer? _server;
  late final UpnpTransportClient _transport;
  final String? Function(InternetAddress target)? localAddressResolver;

  CastSession({
    required this.device,
    required this.source,
    required this.filename,
    required this.title,
    this.localAddressResolver,
    HttpClient Function()? clientFactory,
  }) {
    _transport = UpnpTransportClient(device.controlUrl, clientFactory: clientFactory);
    CastService.registerSession(this);
  }

  factory CastSession.fromFile({
    required CastDevice device,
    required File file,
    required String title,
    String? Function(InternetAddress target)? localAddressResolver,
    HttpClient Function()? clientFactory,
  }) => CastSession(
    device: device,
    source: FileMediaSource(file),
    filename: file.uri.pathSegments.last,
    title: title,
    localAddressResolver: localAddressResolver,
    clientFactory: clientFactory,
  );

  Future<void> start({HttpServer? serverOverride}) async {
    try {
      final localIp = localAddressResolver != null ? localAddressResolver!(device.address) : await CastMediaServer.findLocalAddressFor(device.address);

      if (localIp == null) {
        throw const SocketException('No local Wi-Fi network interface found');
      }

      final mime = castMimeType(filename);
      final server = CastMediaServer(source: source, filename: filename, mimeType: mime, allowedPeerAddress: device.address.address);
      _server = server;

      final mediaUri = await server.start(localIp, serverOverride: serverOverride);
      await _transport.setMediaUri(mediaUri, title: title, mimeType: mime);
      await _transport.play();

      state.value = CastState.playing;
    } catch (e) {
      errorMessage = '$e';
      state.value = CastState.error;
      await _closeServer();
    }
  }

  Future<void> togglePause() async {
    try {
      if (state.value == CastState.playing) {
        await _transport.pause();
        state.value = CastState.paused;
      } else if (state.value == CastState.paused) {
        await _transport.play();
        state.value = CastState.playing;
      }
    } catch (e) {
      errorMessage = '$e';
      state.value = CastState.error;
    }
  }

  Future<void> stop() async {
    CastService.unregisterSession(this);
    try {
      if (state.value != CastState.error) {
        await _transport.stop();
      }
    } catch (_) {}
    await _closeServer();
    state.value = CastState.stopped;
  }

  Future<void> _closeServer() async {
    final s = _server;
    _server = null;
    await s?.stop();
  }

  bool get isServerActive => _server?.isActive ?? false;
}

class CastService {
  static final Set<CastSession> _activeSessions = {};

  static Set<CastSession> get activeSessions => Set.unmodifiable(_activeSessions);

  static void registerSession(CastSession session) => _activeSessions.add(session);
  static void unregisterSession(CastSession session) => _activeSessions.remove(session);

  static Future<void> stopAll() async {
    for (final session in _activeSessions.toList()) {
      try {
        await session.stop();
      } catch (_) {}
    }
    _activeSessions.clear();
  }
}
