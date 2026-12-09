import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../../core/api_client.dart';

class GifResult {
  const GifResult({required this.id, required this.title, required this.width, required this.height, this.preview = '', this.full = ''});

  final String id;
  final String title;
  final int width;
  final int height;
  final String preview;
  final String full;

  double get aspectRatio => width > 0 && height > 0 ? width / height : 1;

  static final _idPattern = RegExp(r'^[A-Za-z0-9]{1,64}$');

  static bool trusted(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasPort) return false;
    return uri.host == 'giphy.com' || uri.host.endsWith('.giphy.com');
  }

  static GifResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final title = json['title'];
    final width = json['width'];
    final height = json['height'];
    final preview = json['preview'];
    final full = json['full'];
    if (id is! String || !_idPattern.hasMatch(id) || title is! String || width is! int || height is! int) return null;
    if (preview is! String || full is! String || !trusted(preview) || !trusted(full)) return null;
    return GifResult(id: id, title: title, width: width, height: height, preview: preview, full: full);
  }
}

class GifService {
  GifService(this._api, {http.Client? client}) : _client = client ?? http.Client();

  final ApiClient _api;
  final http.Client _client;
  final _previews = <String, Uint8List>{};
  int _cached = 0;

  static const _cacheLimit = 24 << 20;
  static const maxPreviewBytes = 2 << 20;
  static const maxFullBytes = 8 << 20;
  static const _timeout = Duration(seconds: 30);

  Future<List<GifResult>> search(String query, {int offset = 0, String? language}) async {
    final body = await _api.getJson(
      '/api/social/gifs',
      query: {if (query.trim().isNotEmpty) 'q': query.trim(), if (offset > 0) 'offset': '$offset', 'lang': ?language},
    );
    return [for (final item in body['gifs'] as List? ?? const []) ?GifResult.fromJson(item)];
  }

  Future<Uint8List> preview(GifResult gif) async {
    final hit = _previews.remove(gif.id);
    if (hit != null) return _previews[gif.id] = hit;
    final bytes = await _download(gif.preview.isEmpty ? 'https://media.giphy.com/media/${gif.id}/200_d.gif' : gif.preview, maxPreviewBytes);
    _previews[gif.id] = bytes;
    _cached += bytes.length;
    while (_cached > _cacheLimit && _previews.isNotEmpty) {
      _cached -= _previews.remove(_previews.keys.first)!.length;
    }
    return bytes;
  }

  Future<Uint8List> full(GifResult gif) => _download(gif.full.isEmpty ? 'https://media.giphy.com/media/${gif.id}/giphy.gif' : gif.full, maxFullBytes);

  Future<Uint8List> _download(String url, int limit) async {
    if (!GifResult.trusted(url)) throw const ApiException(400, 'ERR_INVALID_PAYLOAD');
    final http.StreamedResponse response;
    try {
      response = await _client.send(http.Request('GET', Uri.parse(url))..followRedirects = false).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(0, 'ERR_NETWORK');
    } on http.ClientException {
      throw const ApiException(0, 'ERR_NETWORK');
    }
    if (response.statusCode == 404 || response.statusCode == 403) throw const ApiException(404, 'ERR_NOT_FOUND');
    final type = response.headers['content-type'] ?? '';
    if (response.statusCode != 200 || !type.startsWith('image/gif') || (response.contentLength ?? 0) > limit) {
      throw const ApiException(502, 'ERR_GIFS_UNAVAILABLE');
    }
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(_timeout)) {
        bytes.add(chunk);
        if (bytes.length > limit) throw const ApiException(502, 'ERR_GIFS_UNAVAILABLE');
      }
    } on TimeoutException {
      throw const ApiException(0, 'ERR_NETWORK');
    } on http.ClientException {
      throw const ApiException(0, 'ERR_NETWORK');
    }
    return bytes.takeBytes();
  }
}
