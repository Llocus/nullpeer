import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../crypto/aead.dart';
import '../crypto/kdf.dart';
import 'blob_store.dart';
import 'device_secret_storage.dart';

class SealedDocuments {
  SealedDocuments(this._backing, this._keySource);

  final BlobStore _backing;
  final Future<SecretKey> Function() _keySource;
  Future<SecretKey>? _key;

  Future<SecretKey> get _secret => _key ??= _keySource();

  Future<String> _slot(String name) async {
    final mac = await Hmac.sha256().calculateMac(utf8.encode('nullpeer-document|$name'), secretKey: await _secret);
    return [for (final byte in mac.bytes.take(16)) byte.toRadixString(16).padLeft(2, '0')].join();
  }

  List<int> _aad(String name) => utf8.encode('nullpeer-document-v1|$name');

  Future<Map<String, dynamic>?> load(String name) async {
    final sealed = await _backing.get(await _slot(name));
    if (sealed == null) return null;
    try {
      final decoded = jsonDecode(utf8.decode(await Aead.open(await _secret, sealed, aad: _aad(name))));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> save(String name, Map<String, dynamic> document) async {
    final sealed = await Aead.seal(await _secret, utf8.encode(jsonEncode(document)), aad: _aad(name));
    await _backing.put(await _slot(name), Uint8List.fromList(sealed));
  }

  Future<void> delete(String name) async => _backing.delete(await _slot(name));
}

class DocumentKeys {
  DocumentKeys(this.userId, {FlutterSecureStorage? storage}) : _storage = storage ?? const DeviceSecretStorage();

  final String userId;
  final FlutterSecureStorage _storage;

  Future<SecretKey> load() async {
    final name = 'nullpeer.documents_key.$userId';
    var encoded = await _storage.read(key: name);
    if (encoded == null) {
      encoded = base64Encode(Kdf.randomBytes(32));
      await _storage.write(key: name, value: encoded);
    }
    return SecretKey(base64Decode(encoded));
  }
}
