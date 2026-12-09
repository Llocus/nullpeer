import 'dart:convert';
import 'dart:typed_data';

abstract final class DecodedImages {
  static const _capacity = 128;
  static final _cache = <String, Uint8List>{};

  static Uint8List? of(String encoded) {
    if (encoded.isEmpty) return null;
    final cached = _cache.remove(encoded);
    if (cached != null) {
      _cache[encoded] = cached;
      return cached;
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(encoded);
    } on FormatException {
      return null;
    }
    _cache[encoded] = bytes;
    if (_cache.length > _capacity) _cache.remove(_cache.keys.first);
    return bytes;
  }
}
