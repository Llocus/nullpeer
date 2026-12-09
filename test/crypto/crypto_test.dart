import 'dart:convert';

import 'package:nullpeer/core/crypto/aead.dart';
import 'package:nullpeer/core/crypto/identity.dart';
import 'package:nullpeer/core/crypto/kdf.dart';
import 'package:nullpeer/core/crypto/master_key.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Kdf', () {
    test('derives identical keys for the same password and salt', () async {
      final params = KdfParams(salt: base64Encode(List.filled(16, 7)), memory: 19456, iterations: 1);
      final first = await Kdf.derive('correct horse', params);
      final second = await Kdf.derive('correct horse', params);
      expect(first.authKey, second.authKey);
      expect(await first.vaultKey.extractBytes(), await second.vaultKey.extractBytes());
      expect(base64Decode(first.authKey), hasLength(32));
    });

    test('changes keys when the password changes', () async {
      final params = KdfParams(salt: base64Encode(List.filled(16, 1)), memory: 19456, iterations: 1);
      expect((await Kdf.derive('a', params)).authKey, isNot((await Kdf.derive('b', params)).authKey));
    });

    test('rejects unsupported derivation versions', () {
      expect(() => KdfParams.fromJson({'v': 3, 'salt': 'x', 'm': 1, 't': 1, 'p': 1}), throwsFormatException);
    });

    test('generates well formed recovery codes', () {
      final code = Kdf.generateRecoveryCode();
      expect(code, matches(RegExp(r'^([A-HJ-NP-Z2-9]{4}-){5}[A-HJ-NP-Z2-9]{4}$')));
      expect(Kdf.normalizeRecoveryCode(code.toLowerCase().replaceAll('-', ' ')), code.replaceAll('-', ''));
    });

    test('recovery keys ignore formatting', () async {
      final key = await Kdf.recoveryKey('ABCD-EFGH');
      final same = await Kdf.recoveryKey('abcd efgh');
      expect(await key.extractBytes(), await same.extractBytes());
    });
  });

  group('Aead', () {
    final key = SecretKey(List.filled(32, 3));

    test('round-trips text', () async {
      expect(await Aead.openText(key, await Aead.sealText(key, 'secret')), 'secret');
    });

    test('rejects tampering, wrong keys and wrong associated data', () async {
      final sealed = await Aead.seal(key, utf8.encode('payload'), aad: utf8.encode('context'));
      final tampered = [...sealed]..[sealed.length - 1] ^= 1;
      await expectLater(Aead.open(key, tampered, aad: utf8.encode('context')), throwsA(isA<SecretBoxAuthenticationError>()));
      await expectLater(Aead.open(SecretKey(List.filled(32, 4)), sealed, aad: utf8.encode('context')), throwsA(isA<SecretBoxAuthenticationError>()));
      await expectLater(Aead.open(key, sealed, aad: utf8.encode('other')), throwsA(isA<SecretBoxAuthenticationError>()));
      await expectLater(Aead.open(key, [1, 2, 3]), throwsFormatException);
    });
  });

  group('MasterKey and DeviceIdentity', () {
    test('master signatures verify only for the signed message', () async {
      final master = MasterKey.generate();
      final signature = await master.sign('hello');
      final publicKey = await master.publicKey();
      expect(await MasterKey.verify(publicKey, 'hello', signature), isTrue);
      expect(await MasterKey.verify(publicKey, 'hellO', signature), isFalse);
      expect(await MasterKey.verify(publicKey, 'hello', 'not-base64!'), isFalse);
      expect(MasterKey.fromBase64(master.privateKey).privateKey, master.privateKey);
    });

    test('device identities are deterministic and attested by the master key', () async {
      final master = MasterKey.generate();
      final first = await DeviceIdentity.create(userId: 'u1', masterPrivateKey: master.privateKey, hardwareId: 'lin_abc');
      final second = await DeviceIdentity.create(userId: 'u1', masterPrivateKey: master.privateKey, hardwareId: 'lin_abc');
      final other = await DeviceIdentity.create(userId: 'u1', masterPrivateKey: master.privateKey, hardwareId: 'and_xyz');
      expect(first.deviceId, matches(RegExp(r'^lin_[a-f0-9]{32}$')));
      expect(first.deviceId, second.deviceId);
      expect(await first.signingPublicKey(), await second.signingPublicKey());
      expect(other.deviceId, startsWith('and_'));
      expect(await other.encryptionPublicKey(), isNot(await first.encryptionPublicKey()));
      final message = DeviceIdentity.registrationMessage('u1', first.deviceId, await first.signingPublicKey(), await first.encryptionPublicKey());
      expect(await MasterKey.verify(await master.publicKey(), message, await master.sign(message)), isTrue);
      final data = utf8.encode('payload');
      expect(await DeviceIdentity.verify(await first.signingPublicKey(), data, await first.sign(data)), isTrue);
      expect(await DeviceIdentity.verify(await other.signingPublicKey(), data, await first.sign(data)), isFalse);
    });
  });

  test('large payloads are sealed off the UI isolate in the same format and still refuse tampering', () async {
    final key = SecretKey(List<int>.generate(32, (index) => index));
    final large = List<int>.generate(Aead.offloadAt + 1000, (index) => index % 251);
    final nonce = List<int>.generate(12, (index) => 7);
    final offloaded = await Aead.sealWithNonce(key, nonce, large);
    final inline = await Aead.sealWithNonce(key, nonce, large.sublist(0, 100));
    expect(Aead.nonceOf(offloaded), nonce);
    expect(offloaded.sublist(0, 112), inline.sublist(0, 112));
    expect(await Aead.open(key, offloaded), large);
    final tampered = [...offloaded]..[500] ^= 1;
    await expectLater(Aead.open(key, tampered), throwsA(isA<SecretBoxAuthenticationError>()));
    final text = 'x' * (Aead.offloadAt + 10);
    expect(await Aead.openText(key, await Aead.sealText(key, text)), text);
  });
}
