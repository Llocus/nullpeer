import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'kdf.dart';

class MasterKey {
  MasterKey._(this._seed);

  final List<int> _seed;
  static final _ed25519 = Ed25519();

  factory MasterKey.generate() => MasterKey._(Kdf.randomBytes(32));

  factory MasterKey.fromBase64(String encoded) {
    final seed = base64Decode(encoded);
    if (seed.length != 32) throw const FormatException('master key seed must be 32 bytes');
    return MasterKey._(seed);
  }

  String get privateKey => base64Encode(_seed);

  Future<SimpleKeyPair> get _pair => _ed25519.newKeyPairFromSeed(_seed);

  Future<String> publicKey() async => base64Encode((await (await _pair).extractPublicKey()).bytes);

  Future<String> sign(String message) async {
    final signature = await _ed25519.sign(utf8.encode(message), keyPair: await _pair);
    return base64Encode(signature.bytes);
  }

  static Future<bool> verify(String publicKey, String message, String signature) async {
    try {
      return await _ed25519.verify(
        utf8.encode(message),
        signature: Signature(base64Decode(signature), publicKey: SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519)),
      );
    } on FormatException {
      return false;
    }
  }
}
