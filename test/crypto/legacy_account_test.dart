import 'dart:convert';

import 'package:nullpeer/core/crypto/account_vault.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> oldAppVault(SecretKey key, String masterPrivateKey) async {
  final crypto = DartCryptography();
  final box = await crypto.aesGcm().encrypt(utf8.encode(jsonEncode({'master_priv_key': masterPrivateKey, 'display_name': 'Ana'})), secretKey: key);
  return base64Encode(
    utf8.encode(jsonEncode({'nonce': base64Encode(box.nonce), 'mac': base64Encode(box.mac.bytes), 'cipherText': base64Encode(box.cipherText)})),
  );
}

void main() {
  final master = base64Encode(List.generate(32, (index) => index));

  test('a vault written by the old app opens and is flagged for upgrade', () async {
    final key = SecretKey(List.filled(32, 9));
    final opened = await AccountVault.open(key, await oldAppVault(key, master));
    expect(opened.masterPrivateKey, master);
    expect(opened.legacy, isTrue);
  });

  test('a current vault opens without asking for an upgrade', () async {
    final key = SecretKey(List.filled(32, 4));
    final opened = await AccountVault.open(key, await AccountVault.seal(key, master));
    expect(opened.masterPrivateKey, master);
    expect(opened.legacy, isFalse);
  });

  test('the wrong key never opens either format', () async {
    final key = SecretKey(List.filled(32, 9));
    final wrong = SecretKey(List.filled(32, 8));
    await expectLater(AccountVault.open(wrong, await oldAppVault(key, master)), throwsA(isA<SecretBoxAuthenticationError>()));
    await expectLater(AccountVault.open(wrong, await AccountVault.seal(key, master)), throwsA(isA<SecretBoxAuthenticationError>()));
  });
}
