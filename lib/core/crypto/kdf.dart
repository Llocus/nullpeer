import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'kdf_platform.dart' as platform;

class KdfParams {
  const KdfParams({required this.salt, this.memory = 47104, this.iterations = 2, this.parallelism = 1});

  static const version = 2;

  final String salt;
  final int memory;
  final int iterations;
  final int parallelism;

  factory KdfParams.generate() => KdfParams(salt: base64Encode(Kdf.randomBytes(16)));

  Map<String, dynamic> toJson() => {'v': version, 'salt': salt, 'm': memory, 't': iterations, 'p': parallelism};

  factory KdfParams.fromJson(Map<String, dynamic> json) {
    if (json['v'] != version) throw const FormatException('unsupported key derivation version');
    return KdfParams(
      salt: json['salt'] as String,
      memory: (json['m'] as num).toInt(),
      iterations: (json['t'] as num).toInt(),
      parallelism: (json['p'] as num).toInt(),
    );
  }
}

class DerivedKeys {
  const DerivedKeys({required this.authKey, required this.vaultKey});

  final String authKey;
  final SecretKey vaultKey;
}

class Kdf {
  Kdf._();

  static const _recoveryAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static Future<DerivedKeys> derive(String password, KdfParams params) async {
    final bytes = await platform.argon2Derive(
      password: utf8.encode(password),
      salt: base64Decode(params.salt),
      memory: params.memory,
      iterations: params.iterations,
      parallelism: params.parallelism,
    );
    return DerivedKeys(authKey: base64Encode(bytes.sublist(0, 32)), vaultKey: SecretKey(bytes.sublist(32, 64)));
  }

  static String normalizeRecoveryCode(String code) => code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  static Future<SecretKey> recoveryKey(String code) =>
      _hkdf.deriveKey(secretKey: SecretKey(utf8.encode(normalizeRecoveryCode(code))), nonce: utf8.encode('nullpeer_recovery_salt_V2'));

  static String generateRecoveryCode() {
    final random = Random.secure();
    String block() => List.generate(4, (_) => _recoveryAlphabet[random.nextInt(_recoveryAlphabet.length)]).join();
    return List.generate(6, (_) => block()).join('-');
  }

  static List<int> randomBytes(int count) {
    final random = Random.secure();
    return List<int>.generate(count, (_) => random.nextInt(256));
  }
}
