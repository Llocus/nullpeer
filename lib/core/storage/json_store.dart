import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../crypto/aead.dart';
import '../crypto/kdf.dart';
import 'device_secret_storage.dart';

abstract interface class JsonStore {
  Future<Map<String, dynamic>> load();
  Future<void> save(Map<String, dynamic> data);
}

class MemoryJsonStore implements JsonStore {
  Map<String, dynamic> stored = const {};

  @override
  Future<Map<String, dynamic>> load() async => jsonDecode(jsonEncode(stored)) as Map<String, dynamic>;

  @override
  Future<void> save(Map<String, dynamic> data) async => stored = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
}

class EncryptedJsonStore implements JsonStore {
  EncryptedJsonStore(this.name, this.userId, {FlutterSecureStorage? secure}) : _secure = secure ?? const DeviceSecretStorage();

  final String name;
  final String userId;
  final FlutterSecureStorage _secure;

  String get _dataKey => 'nullpeer.$name.$userId';
  String get _secretKey => 'nullpeer.${name}_key.$userId';

  Future<SecretKey> _key() async {
    var encoded = await _secure.read(key: _secretKey);
    if (encoded == null) {
      encoded = base64Encode(Kdf.randomBytes(32));
      await _secure.write(key: _secretKey, value: encoded);
    }
    return SecretKey(base64Decode(encoded));
  }

  @override
  Future<Map<String, dynamic>> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_dataKey);
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(await Aead.openText(await _key(), raw));
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on SecretBoxAuthenticationError {
      return const {};
    } on FormatException {
      return const {};
    }
  }

  @override
  Future<void> save(Map<String, dynamic> data) async {
    await (await SharedPreferences.getInstance()).setString(_dataKey, await Aead.sealText(await _key(), jsonEncode(data)));
  }
}
