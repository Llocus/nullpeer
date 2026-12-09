import 'dart:convert';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:webcrypto/webcrypto.dart' show fillRandomBytes;

import 'aes_gcm.dart';

class Aead {
  Aead._();

  static const _nonceLength = 12;
  static const _macLength = 16;
  static const offloadAt = 4 << 20;

  static bool _offload(int length) => !kIsWeb && length >= offloadAt;

  static Future<List<int>> seal(SecretKey key, List<int> plaintext, {List<int> aad = const []}) {
    final nonce = Uint8List(_nonceLength);
    fillRandomBytes(nonce);
    return sealWithNonce(key, nonce, plaintext, aad: aad);
  }

  static Future<List<int>> sealWithNonce(SecretKey key, List<int> nonce, List<int> plaintext, {List<int> aad = const []}) async {
    if (nonce.length != _nonceLength) throw const FormatException('invalid nonce');
    final bytes = await key.extractBytes();
    if (!_offload(plaintext.length)) return _seal(bytes, nonce, plaintext, aad);
    return Isolate.run(() => _seal(bytes, nonce, plaintext, aad));
  }

  static Future<Uint8List> _seal(List<int> key, List<int> nonce, List<int> plaintext, List<int> aad) async {
    final sealed = await AesGcm256.encrypt(key, nonce, plaintext, aad: aad);
    return Uint8List(nonce.length + sealed.length)
      ..setRange(0, nonce.length, nonce)
      ..setRange(nonce.length, nonce.length + sealed.length, sealed);
  }

  static List<int> nonceOf(List<int> sealed) {
    if (sealed.length < _nonceLength + _macLength) throw const FormatException('sealed payload too short');
    return sealed.sublist(0, _nonceLength);
  }

  static Future<List<int>> open(SecretKey key, List<int> sealed, {List<int> aad = const []}) async {
    if (sealed.length < _nonceLength + _macLength) throw const FormatException('sealed payload too short');
    final bytes = await key.extractBytes();
    if (!_offload(sealed.length)) return _open(bytes, sealed, aad);
    return Isolate.run(() => _open(bytes, sealed, aad));
  }

  static Future<Uint8List> _open(List<int> key, List<int> sealed, List<int> aad) {
    final view = sealed is Uint8List ? sealed : Uint8List.fromList(sealed);
    return AesGcm256.decrypt(key, Uint8List.sublistView(view, 0, _nonceLength), Uint8List.sublistView(view, _nonceLength), aad: aad);
  }

  static Future<String> sealText(SecretKey key, String plaintext) async => base64Encode(await seal(key, utf8.encode(plaintext)));

  static Future<String> openText(SecretKey key, String sealed) async => utf8.decode(await open(key, base64Decode(sealed)));
}
