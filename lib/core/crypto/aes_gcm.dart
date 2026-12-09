import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretBoxAuthenticationError;
import 'package:webcrypto/webcrypto.dart';

class AesGcm256 {
  AesGcm256._();

  static const tagLength = 16;

  static Future<AesGcmSecretKey> _import(List<int> key) {
    if (key.length != 32) throw ArgumentError.value(key.length, 'key', 'must be 32 bytes');
    return AesGcmSecretKey.importRawKey(key);
  }

  static Future<Uint8List> encrypt(List<int> key, List<int> nonce, List<int> plain, {List<int> aad = const []}) async =>
      (await _import(key)).encryptBytes(plain, nonce, additionalData: aad, tagLength: tagLength * 8);

  static Future<Uint8List> decrypt(List<int> key, List<int> nonce, List<int> sealed, {List<int> aad = const []}) async {
    if (sealed.length < tagLength) throw SecretBoxAuthenticationError();
    try {
      return await (await _import(key)).decryptBytes(sealed, nonce, additionalData: aad, tagLength: tagLength * 8);
    } on OperationError {
      throw SecretBoxAuthenticationError();
    }
  }
}
