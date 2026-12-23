import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../crypto/aead.dart';
import '../crypto/kdf.dart';
import '../crypto/segmented_media.dart';
import '../files/file_io_stream.dart';
import 'blob_store.dart';
import 'device_secret_storage.dart';

class VaultRecord {
  const VaultRecord({
    required this.content,
    required this.key,
    required this.nonce,
    required this.digest,
    required this.size,
    required this.created,
    required this.used,
    this.permanent = false,
    this.have = '',
  });

  final String content;
  final String key;
  final String nonce;
  final String digest;
  final int size;
  final int created;
  final int used;
  final bool permanent;
  final String have;

  bool get streamed => have.isNotEmpty;

  VaultRecord copyWith({int? used, bool? permanent, String? have, String? digest}) => VaultRecord(
    content: content,
    key: key,
    nonce: nonce,
    digest: digest ?? this.digest,
    size: size,
    created: created,
    used: used ?? this.used,
    permanent: permanent ?? this.permanent,
    have: have ?? this.have,
  );

  Map<String, dynamic> toJson() => {
    'c': content,
    'k': key,
    'n': nonce,
    'd': digest,
    's': size,
    't': created,
    'u': used,
    if (permanent) 'p': true,
    if (have.isNotEmpty) 'h': have,
  };

  static VaultRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final content = json['c'];
    final key = json['k'];
    final nonce = json['n'];
    final digest = json['d'];
    final size = json['s'];
    final created = json['t'];
    final used = json['u'];
    final have = json['h'] ?? '';
    if (content is! String || key is! String || nonce is! String || digest is! String || size is! int || created is! int || used is! int || have is! String) {
      return null;
    }
    return VaultRecord(
      content: content,
      key: key,
      nonce: nonce,
      digest: digest,
      size: size,
      created: created,
      used: used,
      permanent: json['p'] == true,
      have: have,
    );
  }
}

class VaultContent {
  const VaultContent({required this.stored, required this.size, required this.compressed, this.segments = 0});

  final int stored;
  final int size;
  final bool compressed;
  final int segments;

  Map<String, dynamic> toJson() => {'b': stored, 's': size, if (compressed) 'z': true, if (segments > 0) 'g': segments};

  static VaultContent? fromJson(Object? json) {
    if (json is! Map) return null;
    final stored = json['b'];
    final size = json['s'];
    final segments = json['g'] ?? 0;
    if (stored is! int || size is! int || segments is! int || segments < 0) return null;
    return VaultContent(stored: stored, size: size, compressed: json['z'] == true, segments: segments);
  }
}

class StreamState {
  const StreamState({required this.size, required this.manifest, required this.present});

  final int size;
  final Uint8List? manifest;
  final Uint8List present;

  int get segments => SegmentedMedia.count(size);

  bool has(int index) => index >= 0 && index < segments && present[index >> 3] & (1 << (index & 7)) != 0;

  int get available => [
    for (var index = 0; index < segments; index++)
      if (has(index)) index,
  ].length;

  bool get complete => available == segments;
}

class VaultUsage {
  const VaultUsage({required this.files, required this.stored, required this.logical, required this.permanent});

  final int files;
  final int stored;
  final int logical;
  final int permanent;

  int get saved => logical > stored ? logical - stored : 0;
}

abstract interface class SegmentSource {
  Future<Uint8List?> manifest(String blobId);
  Future<Uint8List?> sealedSegments(String blobId, int from, int count);
}

class MediaVault implements BlobSource, SegmentSource {
  MediaVault(this._backing, this._keySource, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final BlobStore _backing;
  final Future<SecretKey> Function() _keySource;
  late final SecretKey _key;
  final DateTime Function() _now;
  final Map<String, VaultRecord> _records = {};
  final Map<String, VaultContent> _contents = {};
  Future<void>? _loaded;
  Timer? _persist;
  String? _indexName;

  static final _mediaAad = utf8.encode('nullpeer-media-v1');
  static final _idPattern = RegExp(r'^[0-9a-f]{32}$');
  static const _incompressible = {
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    'audio/mpeg',
    'audio/ogg',
    'audio/aac',
    'audio/mp4',
    'application/zip',
    'application/gzip',
    'application/vnd.rar',
    'application/x-7z-compressed',
  };

  Future<String> _name(List<int> data) async {
    await _ensure();
    if (kIsWeb || data.length < Aead.offloadAt) return _hmac(data);
    final key = await _key.extractBytes();
    return _hexMacApart(key, data);
  }

  static Future<String> _hexMacApart(List<int> key, List<int> data) => Isolate.run(() => _hexMac(key, data));

  static Future<String> _hexMac(List<int> key, List<int> data) async {
    final mac = await Hmac.sha256().calculateMac(data, secretKey: SecretKey(key));
    return [for (final byte in mac.bytes.take(16)) byte.toRadixString(16).padLeft(2, '0')].join();
  }

  Future<String> _hmac(List<int> data) async {
    final mac = await Hmac.sha256().calculateMac(data, secretKey: _key);
    return [for (final byte in mac.bytes.take(16)) byte.toRadixString(16).padLeft(2, '0')].join();
  }

  List<int> _contentAad(String name) => utf8.encode('nullpeer-vault-v1|$name');

  Future<void> _ensure() => _loaded ??= _load();

  Future<void> _load() async {
    _key = await _keySource();
    final name = _indexName = await _hmac(utf8.encode('nullpeer-vault-index'));
    final sealed = await _backing.get(name);
    if (sealed == null) return;
    try {
      final json = jsonDecode(utf8.decode(await Aead.open(_key, sealed, aad: _contentAad(name))));
      if (json is! Map) return;
      final records = json['records'];
      final contents = json['contents'];
      if (contents is Map) {
        for (final entry in contents.entries) {
          if (entry.key is String) {
            if (VaultContent.fromJson(entry.value) case final content?) _contents[entry.key as String] = content;
          }
        }
      }
      if (records is Map) {
        for (final entry in records.entries) {
          if (entry.key is String) {
            if (VaultRecord.fromJson(entry.value) case final record? when _contents.containsKey(record.content)) _records[entry.key as String] = record;
          }
        }
      }
    } on Exception {
      _records.clear();
      _contents.clear();
    }
  }

  void _schedule() {
    _persist?.cancel();
    _persist = Timer(const Duration(milliseconds: 300), () => unawaited(flush()));
  }

  Future<void> flush() async {
    _persist?.cancel();
    _persist = null;
    await _ensure();
    final name = _indexName!;
    final json = {
      'records': {for (final entry in _records.entries) entry.key: entry.value.toJson()},
      'contents': {for (final entry in _contents.entries) entry.key: entry.value.toJson()},
    };
    await _backing.put(name, Uint8List.fromList(await Aead.seal(_key, utf8.encode(jsonEncode(json)), aad: _contentAad(name))));
  }

  int _references(String content) => _records.values.where((record) => record.content == content).length;

  Future<void> store({
    required String blobId,
    required Uint8List plaintext,
    required List<int> key,
    required List<int> nonce,
    required String digest,
    required String mime,
    bool permanent = false,
  }) async {
    if (!_idPattern.hasMatch(blobId)) throw ArgumentError('invalid blob id');
    await _ensure();
    final name = await _name(plaintext);
    if (!_contents.containsKey(name) || await _backing.get(name) == null) {
      var body = plaintext;
      var compressed = false;
      if (!_incompressible.contains(mime) && !mime.startsWith('video/') && plaintext.length > 1024) {
        final packed = GZipEncoder().encodeBytes(plaintext);
        if (packed.length < plaintext.length * 0.95) {
          body = Uint8List.fromList(packed);
          compressed = true;
        }
      }
      final sealed = Uint8List.fromList(await Aead.seal(_key, body, aad: _contentAad(name)));
      await _backing.put(name, sealed);
      _contents[name] = VaultContent(stored: sealed.length, size: plaintext.length, compressed: compressed);
    }
    final previous = _records[blobId];
    final at = _now().millisecondsSinceEpoch;
    _records[blobId] = VaultRecord(
      content: name,
      key: base64Encode(key),
      nonce: base64Encode(nonce),
      digest: digest,
      size: plaintext.length,
      created: previous?.created ?? at,
      used: at,
      permanent: permanent || (previous?.permanent ?? false),
    );
    if (previous != null && previous.content != name) await _release(previous.content);
    _schedule();
  }

  Future<Uint8List?> plaintext(String blobId) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null) return null;
    if (record.streamed) return _assemble(blobId, record);
    final content = _contents[record.content];
    final sealed = await _backing.get(record.content);
    if (content == null || sealed == null) {
      await _drop(blobId);
      return null;
    }
    final List<int> body;
    try {
      body = await Aead.open(_key, sealed, aad: _contentAad(record.content));
    } on SecretBoxAuthenticationError {
      await _drop(blobId);
      return null;
    }
    final plain = Uint8List.fromList(content.compressed ? GZipDecoder().decodeBytes(body) : body);
    if (plain.length != record.size) {
      await _drop(blobId);
      return null;
    }
    _records[blobId] = record.copyWith(used: _now().millisecondsSinceEpoch);
    _schedule();
    return plain;
  }

  @override
  Future<Uint8List?> get(String blobId) async {
    await _ensure();
    if (_records[blobId]?.streamed ?? false) return null;
    final plain = await plaintext(blobId);
    final record = _records[blobId];
    if (plain == null || record == null) return null;
    final sealed = Uint8List.fromList(await Aead.sealWithNonce(SecretKey(base64Decode(record.key)), base64Decode(record.nonce), plain, aad: _mediaAad));
    return sha256.convert(sealed).toString() == record.digest ? sealed : null;
  }

  Future<Set<String>> ids({Duration olderThan = Duration.zero}) async {
    await _ensure();
    final cutoff = _now().subtract(olderThan).millisecondsSinceEpoch;
    return {
      for (final entry in _records.entries)
        if (entry.value.created <= cutoff) entry.key,
    };
  }

  Future<bool> contains(String blobId) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null) return false;
    return !record.streamed || _state(record).complete;
  }

  Future<void> _release(String content) async {
    if (_references(content) > 0) return;
    final removed = _contents.remove(content);
    if (removed != null && removed.segments > 0) {
      await _backing.delete(await _hmac(utf8.encode('$content|m')));
      for (var index = 0; index < removed.segments; index++) {
        await _backing.delete(await _hmac(utf8.encode('$content|$index')));
      }
    }
    await _backing.delete(content);
  }

  Future<String> _segmentName(String content, int index) => _hmac(utf8.encode('$content|$index'));

  StreamState _state(VaultRecord record, {Uint8List? manifest}) => StreamState(size: record.size, manifest: manifest, present: base64Decode(record.have));

  static String _bitmap(int segments, {bool full = false}) {
    final bytes = Uint8List((segments + 7) >> 3);
    if (full) {
      for (var index = 0; index < segments; index++) {
        bytes[index >> 3] |= 1 << (index & 7);
      }
    }
    return base64Encode(bytes);
  }

  Future<void> beginStream({required String blobId, required List<int> key, required int size, String digest = '', Uint8List? manifest}) async {
    if (!_idPattern.hasMatch(blobId)) throw ArgumentError('invalid blob id');
    final segments = SegmentedMedia.count(size);
    if (segments == 0) throw ArgumentError('empty stream');
    await _ensure();
    final previous = _records[blobId];
    if (previous != null && previous.streamed && previous.size == size && previous.key == base64Encode(key)) {
      if (manifest != null && previous.digest.isEmpty) await setManifest(blobId, manifest);
      return;
    }
    if (previous != null) await _drop(blobId);
    final content = await _hmac(utf8.encode('stream|$blobId'));
    _contents[content] = VaultContent(stored: 0, size: size, compressed: false, segments: segments);
    final at = _now().millisecondsSinceEpoch;
    _records[blobId] = VaultRecord(
      content: content,
      key: base64Encode(key),
      nonce: '',
      digest: digest,
      size: size,
      created: at,
      used: at,
      permanent: previous?.permanent ?? false,
      have: _bitmap(segments),
    );
    if (manifest != null) await setManifest(blobId, manifest);
    _schedule();
  }

  Future<bool> setManifest(String blobId, Uint8List manifest) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed || manifest.length != SegmentedMedia.count(record.size) * SegmentedMedia.hashLength) return false;
    final digest = SegmentedMedia.digestOf(manifest);
    if (record.digest.isNotEmpty && record.digest != digest) return false;
    final name = await _hmac(utf8.encode('${record.content}|m'));
    await _backing.put(name, Uint8List.fromList(await Aead.seal(_key, manifest, aad: _contentAad(name))));
    _records[blobId] = record.copyWith(digest: digest);
    _schedule();
    return true;
  }

  @override
  Future<Uint8List?> manifest(String blobId) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed || record.digest.isEmpty) return null;
    final name = await _hmac(utf8.encode('${record.content}|m'));
    final sealed = await _backing.get(name);
    if (sealed == null) return null;
    try {
      final manifest = Uint8List.fromList(await Aead.open(_key, sealed, aad: _contentAad(name)));
      return SegmentedMedia.digestOf(manifest) == record.digest ? manifest : null;
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  Future<StreamState?> streamState(String blobId) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed) return null;
    return _state(record);
  }

  Future<void> putSegment(String blobId, int index, Uint8List plain) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed) throw StateError('unknown stream');
    if (index < 0 || index >= SegmentedMedia.count(record.size) || plain.length != SegmentedMedia.plainLength(record.size, index)) {
      throw ArgumentError('invalid segment');
    }
    final name = await _segmentName(record.content, index);
    final sealed = Uint8List.fromList(await Aead.seal(_key, plain, aad: _contentAad(name)));
    await _backing.put(name, sealed, durable: false);
    final current = _records[blobId];
    if (current == null || current.content != record.content) return;
    final present = base64Decode(current.have);
    final had = present[index >> 3] & (1 << (index & 7)) != 0;
    present[index >> 3] |= 1 << (index & 7);
    _records[blobId] = current.copyWith(have: base64Encode(present));
    final content = _contents[record.content];
    if (content != null && !had) {
      _contents[record.content] = VaultContent(stored: content.stored + sealed.length, size: content.size, compressed: false, segments: content.segments);
    }
    _schedule();
  }

  Future<Uint8List?> segment(String blobId, int index) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed || !_state(record).has(index)) return null;
    final name = await _segmentName(record.content, index);
    final sealed = await _backing.get(name);
    Uint8List? plain;
    if (sealed != null) {
      try {
        plain = Uint8List.fromList(await Aead.open(_key, sealed, aad: _contentAad(name)));
      } on SecretBoxAuthenticationError {
        plain = null;
      }
    }
    if (plain == null || plain.length != SegmentedMedia.plainLength(record.size, index)) {
      final current = _records[blobId];
      if (current != null && current.streamed) {
        final present = base64Decode(current.have);
        present[index >> 3] &= ~(1 << (index & 7));
        _records[blobId] = current.copyWith(have: base64Encode(present));
        _schedule();
      }
      return null;
    }
    return plain;
  }

  @override
  Future<Uint8List?> sealedSegments(String blobId, int from, int count) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null || !record.streamed || record.digest.isEmpty) return null;
    final segments = SegmentedMedia.count(record.size);
    if (from < 0 || count <= 0 || from + count > segments) return null;
    final key = base64Decode(record.key);
    final output = BytesBuilder(copy: false);
    for (var index = from; index < from + count; index++) {
      final plain = await segment(blobId, index);
      if (plain == null) return null;
      output.add(await SegmentedMedia.seal(key, index, index == segments - 1, plain));
    }
    _records[blobId] = (_records[blobId] ?? record).copyWith(used: _now().millisecondsSinceEpoch);
    _schedule();
    return output.takeBytes();
  }

  Future<Uint8List?> _assemble(String blobId, VaultRecord record) async {
    final segments = SegmentedMedia.count(record.size);
    if (!_state(record).complete) return null;
    final output = BytesBuilder(copy: false);
    for (var index = 0; index < segments; index++) {
      final plain = await segment(blobId, index);
      if (plain == null) return null;
      output.add(plain);
    }
    _records[blobId] = (_records[blobId] ?? record).copyWith(used: _now().millisecondsSinceEpoch);
    _schedule();
    return output.takeBytes();
  }

  Future<bool> assembleToFile(String blobId, String destinationPath) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null) return false;
    final writer = await openDiskFileWriter(destinationPath);
    var ok = false;
    try {
      if (record.streamed) {
        if (!_state(record).complete) return false;
        final segments = SegmentedMedia.count(record.size);
        for (var index = 0; index < segments; index++) {
          final plain = await segment(blobId, index);
          if (plain == null) return false;
          await writer.write(plain);
        }
      } else {
        final plain = await plaintext(blobId);
        if (plain == null) return false;
        await writer.write(plain);
      }
      ok = true;
    } finally {
      if (ok) {
        await writer.close();
      } else {
        await writer.abort();
      }
    }
    _records[blobId] = (_records[blobId] ?? record).copyWith(used: _now().millisecondsSinceEpoch);
    _schedule();
    return ok;
  }

  Future<void> _drop(String blobId) async {
    final record = _records.remove(blobId);
    if (record != null) await _release(record.content);
    _schedule();
  }

  Future<void> delete(String blobId) async {
    await _ensure();
    await _drop(blobId);
  }

  Future<bool> isPermanent(String blobId) async {
    await _ensure();
    return _records[blobId]?.permanent ?? false;
  }

  Future<Set<String>> permanentIds() async {
    await _ensure();
    return {
      for (final entry in _records.entries)
        if (entry.value.permanent) entry.key,
    };
  }

  Future<bool> setPermanent(String blobId, bool permanent) async {
    await _ensure();
    final record = _records[blobId];
    if (record == null) return false;
    _records[blobId] = record.copyWith(permanent: permanent);
    _schedule();
    return true;
  }

  Future<VaultUsage> usage() async {
    await _ensure();
    final permanentContents = {
      for (final record in _records.values)
        if (record.permanent) record.content,
    };
    return VaultUsage(
      files: _records.length,
      stored: _contents.values.fold(0, (sum, content) => sum + content.stored),
      logical: _records.values.fold(0, (sum, record) => sum + record.size),
      permanent: permanentContents.fold(0, (sum, name) => sum + (_contents[name]?.stored ?? 0)),
    );
  }

  Future<int> enforce({int maxBytes = 0, Duration? maxAge, Set<String> keep = const {}}) async {
    await _ensure();
    final before = _contents.values.fold(0, (sum, content) => sum + content.stored);
    bool removable(MapEntry<String, VaultRecord> entry) => !entry.value.permanent && !keep.contains(entry.key);
    if (maxAge != null) {
      final cutoff = _now().subtract(maxAge).millisecondsSinceEpoch;
      for (final entry in _records.entries.where((entry) => removable(entry) && entry.value.used < cutoff).toList()) {
        await _drop(entry.key);
      }
    }
    if (maxBytes > 0) {
      var total = _contents.values.fold(0, (sum, content) => sum + content.stored);
      final candidates = _records.entries.where(removable).toList()..sort((a, b) => a.value.used.compareTo(b.value.used));
      for (final entry in candidates) {
        if (total <= maxBytes) break;
        final content = entry.value.content;
        await _drop(entry.key);
        if (!_contents.containsKey(content)) total = _contents.values.fold(0, (sum, content) => sum + content.stored);
      }
    }
    await flush();
    final after = _contents.values.fold(0, (sum, content) => sum + content.stored);
    return before - after;
  }
}

class VaultKeys {
  VaultKeys(this.userId, {FlutterSecureStorage? storage}) : _storage = storage ?? const DeviceSecretStorage();

  final String userId;
  final FlutterSecureStorage _storage;

  Future<SecretKey> load() async {
    final name = 'nullpeer.vault_key.$userId';
    var encoded = await _storage.read(key: name);
    if (encoded == null) {
      encoded = base64Encode(Kdf.randomBytes(32));
      await _storage.write(key: name, value: encoded);
    }
    return SecretKey(base64Decode(encoded));
  }
}
