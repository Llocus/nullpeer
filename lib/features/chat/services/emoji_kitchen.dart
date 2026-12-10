import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../../core/api_client.dart';

class KitchenMix {
  const KitchenMix(this.left, this.right, this.url);

  final String left;
  final String right;
  final Uri url;
}

class EmojiKitchen {
  EmojiKitchen._();

  static final instance = EmojiKitchen._();

  static const asset = 'assets/data/emoji_kitchen.txt.gz';
  static const host = 'www.gstatic.com';
  static const maxBytes = 1 << 20;
  static const _timeout = Duration(seconds: 20);

  final ready = ValueNotifier(false);
  List<String> _codes = const [];
  Map<String, int> _index = const {};
  List<String> _dates = const [];
  List<Map<int, int>> _pairs = const [];
  Future<void>? _loading;

  Future<void> load() => _loading ??= _read();

  Future<void> _read() async {
    try {
      final data = await rootBundle.load(asset);
      parse(utf8.decode(const GZipDecoder().decodeBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))));
    } on Exception {
      _loading = null;
    }
  }

  @visibleForTesting
  void parse(String text) {
    final lines = text.split('\n');
    _codes = lines[0].split('|');
    _index = {for (final (index, code) in _codes.indexed) code: index};
    _dates = lines[1].split('|');
    _pairs = [
      for (var index = 0; index < _codes.length; index++)
        {
          if (index + 2 < lines.length && lines[index + 2].isNotEmpty)
            for (final entry in lines[index + 2].split(',')) int.parse(entry.split('.')[0], radix: 36): int.parse(entry.split('.')[1], radix: 36),
        },
    ];
    ready.value = true;
  }

  static String codeOf(String emoji) => [for (final rune in emoji.runes) rune.toRadixString(16)].join('-');

  int? _find(String emoji) {
    final code = codeOf(emoji);
    return _index[code] ?? _index[code.replaceAll('-fe0f', '')] ?? _index['$code-fe0f'];
  }

  bool knows(String emoji) => _find(emoji) != null;

  Uri _url(int left, int right, int date) {
    String part(int index) => 'u${_codes[index].replaceAll('-', '-u')}';
    return Uri.https(host, '/android/keyboard/emojikitchen/${_dates[date]}/${part(left)}/${part(left)}_${part(right)}.png');
  }

  String _emoji(int index) => String.fromCharCodes([for (final part in _codes[index].split('-')) int.parse(part, radix: 16)]);

  KitchenMix? mix(String a, String b) {
    final left = _find(a);
    final right = _find(b);
    if (left == null || right == null) return null;
    if (_pairs[left][right] case final date?) return KitchenMix(a, b, _url(left, right, date));
    if (_pairs[right][left] case final date?) return KitchenMix(b, a, _url(right, left, date));
    return null;
  }

  List<KitchenMix> partners(String emoji, List<String> preferred, {int limit = 12}) {
    final index = _find(emoji);
    if (index == null) return const [];
    final result = <KitchenMix>[];
    final seen = <int>{};
    void add(int other) {
      if (result.length >= limit || !seen.add(other)) return;
      if (_pairs[index][other] case final date?) {
        result.add(KitchenMix(emoji, _emoji(other), _url(index, other, date)));
      } else if (_pairs[other][index] case final date?) {
        result.add(KitchenMix(_emoji(other), emoji, _url(other, index, date)));
      }
    }

    for (final candidate in preferred) {
      if (_find(candidate) case final other?) add(other);
    }
    for (final other in _pairs[index].keys) {
      add(other);
    }
    return result;
  }

  static bool trusted(Uri url) =>
      url.scheme == 'https' && url.host == host && url.path.startsWith('/android/keyboard/emojikitchen/') && url.path.endsWith('.png');

  Future<Uint8List> download(Uri url, {http.Client? client}) async {
    if (!trusted(url)) throw const ApiException(400, 'ERR_INVALID_PAYLOAD');
    final owned = client == null;
    final fetcher = client ?? http.Client();
    try {
      final response = await fetcher.get(url).timeout(_timeout);
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode != 200 || !type.startsWith('image/png') || response.bodyBytes.length > maxBytes) {
        throw const ApiException(502, 'ERR_NOT_FOUND');
      }
      return response.bodyBytes;
    } on TimeoutException {
      throw const ApiException(0, 'ERR_NETWORK');
    } on Exception catch (error) {
      if (error is ApiException) rethrow;
      throw const ApiException(0, 'ERR_NETWORK');
    } finally {
      if (owned) fetcher.close();
    }
  }
}
