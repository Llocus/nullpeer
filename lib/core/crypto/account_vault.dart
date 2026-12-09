import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'aead.dart';

class OpenedVault {
  const OpenedVault({required this.masterPrivateKey, required this.legacy});

  final String masterPrivateKey;
  final bool legacy;
}

abstract final class AccountVault {
  static const field = 'master_private_key';
  static const _legacyField = 'master_priv_key';
  static final _aes = AesGcm.with256bits();

  static Future<String> seal(SecretKey key, String masterPrivateKey) => Aead.sealText(key, jsonEncode({field: masterPrivateKey}));

  static Future<OpenedVault> open(SecretKey key, String sealed) async {
    final legacyBox = _legacyBox(sealed);
    final plain = legacyBox == null ? await Aead.openText(key, sealed) : utf8.decode(await _aes.decrypt(legacyBox, secretKey: key));
    final decoded = jsonDecode(plain);
    if (decoded is! Map) throw const FormatException('vault is not an object');
    final current = decoded[field];
    final old = decoded[_legacyField];
    final masterPrivateKey = current is String ? current : old;
    if (masterPrivateKey is! String || masterPrivateKey.isEmpty) throw const FormatException('vault has no master key');
    return OpenedVault(masterPrivateKey: masterPrivateKey, legacy: legacyBox != null || current is! String);
  }

  static SecretBox? _legacyBox(String sealed) {
    try {
      final envelope = jsonDecode(utf8.decode(base64Decode(sealed)));
      if (envelope is! Map) return null;
      final nonce = envelope['nonce'];
      final mac = envelope['mac'];
      final cipherText = envelope['cipherText'];
      if (nonce is! String || mac is! String || cipherText is! String) return null;
      return SecretBox(base64Decode(cipherText), nonce: base64Decode(nonce), mac: Mac(base64Decode(mac)));
    } on FormatException {
      return null;
    }
  }
}
