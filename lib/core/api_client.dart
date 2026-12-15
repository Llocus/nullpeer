import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'i18n/translations.dart';
import 'time/network_clock.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.errorCode);

  final int statusCode;
  final String errorCode;

  bool get isUnauthorized => statusCode == 401;
  bool get isRateLimited => statusCode == 429;
  bool get isNetwork => statusCode == 0;

  @override
  String toString() => 'ApiException($statusCode, $errorCode)';
}

typedef Json = Map<String, dynamic>;

class ApiClient {
  ApiClient(this.baseUrl, {http.Client? client, this.timeout = const Duration(seconds: 20)}) : _client = client ?? http.Client();

  final String baseUrl;
  final Duration timeout;

  static const transferTimeout = Duration(minutes: 10);
  final http.Client _client;
  String? _token;
  void Function()? onUnauthorized;

  String? get token => _token;

  void setToken(String? token) => _token = token;

  Map<String, String> _headers(String? bearer) => {
    'Content-Type': 'application/json',
    'Accept-Language': I18n.instance.current,
    if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
  };

  Uri uri(String path, [Map<String, String>? query]) {
    final resolved = Uri.parse(baseUrl).resolve(path);
    return query == null || query.isEmpty ? resolved : resolved.replace(queryParameters: query);
  }

  Future<http.Response> _send(http.Request request, {String? bearer, Duration? limit}) async {
    final http.Response response;
    final sent = DateTime.now();
    try {
      response = await http.Response.fromStream(await _client.send(request).timeout(limit ?? timeout));
      NetworkClock.observe(response.headers['date'], sent: sent, received: DateTime.now());
    } on TimeoutException {
      throw const ApiException(0, 'ERR_TIMEOUT');
    } on http.ClientException {
      throw const ApiException(0, 'ERR_NETWORK');
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return response;
    final error = ApiException(response.statusCode, _errorCode(response.statusCode, response.body));
    if (error.isUnauthorized && bearer == null && _token != null) onUnauthorized?.call();
    throw error;
  }

  Future<dynamic> request(String method, String path, {Object? body, Map<String, String>? query, String? bearer}) async {
    final request = http.Request(method, uri(path, query))..headers.addAll(_headers(bearer ?? _token));
    if (body != null) request.body = jsonEncode(body);
    final text = (await _send(request, bearer: bearer)).body.trim();
    return text.isEmpty ? null : jsonDecode(text);
  }

  Future<Json> uploadBytes(String path, List<int> bytes) async {
    final request = http.Request('POST', uri(path))
      ..headers.addAll({..._headers(_token), 'Content-Type': 'application/octet-stream'})
      ..bodyBytes = bytes;
    final text = (await _send(request, limit: transferTimeout)).body.trim();
    return _asJson(text.isEmpty ? null : jsonDecode(text));
  }

  Future<Uint8List> downloadBytes(String path) async {
    final request = http.Request('GET', uri(path))..headers.addAll(_headers(_token));
    return (await _send(request, limit: transferTimeout)).bodyBytes;
  }

  static String? _bodyCode(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map && decoded['error_code'] is String ? decoded['error_code'] as String : null;
    } on FormatException {
      return null;
    }
  }

  static String _errorCode(int status, String body) {
    final code = _bodyCode(body);
    if (code != null) return code;
    return switch (status) {
      401 => 'ERR_UNAUTHORIZED',
      404 => 'ERR_NOT_FOUND',
      429 => 'ERR_TOO_MANY_REQUESTS',
      >= 500 => 'ERR_INTERNAL',
      _ => 'ERR_UNKNOWN',
    };
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) => request('GET', path, query: query);

  Future<dynamic> post(String path, {Object? body}) => request('POST', path, body: body ?? const {});

  Future<dynamic> put(String path, {Object? body}) => request('PUT', path, body: body ?? const {});

  Future<dynamic> delete(String path) => request('DELETE', path);

  Future<Json> getJson(String path, {Map<String, String>? query}) async => _asJson(await get(path, query: query));

  Future<Json> postJson(String path, {Object? body}) async => _asJson(await post(path, body: body));

  Future<Json> putJson(String path, {Object? body}) async => _asJson(await put(path, body: body));

  static Json _asJson(dynamic value) => value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};
}
