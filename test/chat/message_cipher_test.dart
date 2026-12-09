import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nullpeer/core/crypto/identity.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/security/services/double_ratchet_service.dart';

class MemoryRatchetStorage implements RatchetStorage {
  final Map<String, Map<String, dynamic>> store = {};

  @override
  Future<Map<String, dynamic>?> load(String peerKey) async => store[peerKey] == null ? null : jsonDecode(jsonEncode(store[peerKey]!)) as Map<String, dynamic>;

  @override
  Future<void> save(String peerKey, Map<String, dynamic> record) async => store[peerKey] = jsonDecode(jsonEncode(record)) as Map<String, dynamic>;

  @override
  Future<void> delete(String peerKey) async => store.remove(peerKey);
}

void main() {
  late DeviceIdentity aliceIdentity;
  late DeviceIdentity bobIdentity;
  late MemoryRatchetStorage aliceStorage;
  late MemoryRatchetStorage bobStorage;
  late DoubleRatchetService aliceRatchet;
  late DoubleRatchetService bobRatchet;
  late MessageCipher aliceCipher;
  late MessageCipher bobCipher;

  setUp(() async {
    aliceIdentity = await DeviceIdentity.create(userId: 'alice-user', masterPrivateKey: 'alice-master-key', hardwareId: 'alice-hw');
    bobIdentity = await DeviceIdentity.create(userId: 'bob-user', masterPrivateKey: 'bob-master-key', hardwareId: 'bob-hw');
    aliceStorage = MemoryRatchetStorage();
    bobStorage = MemoryRatchetStorage();
    aliceRatchet = DoubleRatchetService(storage: aliceStorage, myDeviceId: aliceIdentity.deviceId, myIdentity: aliceIdentity.encryptionPair);
    bobRatchet = DoubleRatchetService(storage: bobStorage, myDeviceId: bobIdentity.deviceId, myIdentity: bobIdentity.encryptionPair);
    aliceCipher = MessageCipher(userId: 'alice-user', identity: aliceIdentity, ratchet: aliceRatchet);
    bobCipher = MessageCipher(userId: 'bob-user', identity: bobIdentity, ratchet: bobRatchet);
  });

  test('v1 encrypt/decrypt roundtrip without ratchet', () async {
    final noRatchetAlice = MessageCipher(userId: 'alice-user', identity: aliceIdentity);
    final noRatchetBob = MessageCipher(userId: 'bob-user', identity: bobIdentity);

    final aliceDevice = PublicDevice(
      deviceId: aliceIdentity.deviceId,
      signingKey: base64Encode((await aliceIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await aliceIdentity.encryptionPair.extractPublicKey()).bytes),
    );
    final bobDevice = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
    );

    final message = {'text': 'hello', 'at': '2025-01-01T00:00:00Z'};
    final encrypted = await noRatchetAlice.encrypt('bob-user', bobDevice, message);
    expect(encrypted['v'], 1);

    final decrypted = await noRatchetBob.decrypt('alice-user', aliceDevice, encrypted);
    expect(decrypted, isNotNull);
    expect(decrypted!['text'], 'hello');
  });

  test('v2 encrypt/decrypt with Double Ratchet', () async {
    final bobDevice = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final message = {'text': 'forward secret', 'at': '2025-01-01T00:00:00Z'};
    final encrypted = await aliceCipher.encrypt('bob-user', bobDevice, message, forwardSecret: true);
    expect(encrypted['v'], 2);

    final aliceDevice = PublicDevice(
      deviceId: aliceIdentity.deviceId,
      signingKey: base64Encode((await aliceIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await aliceIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final decrypted = await bobCipher.decrypt('alice-user', aliceDevice, encrypted);
    expect(decrypted, isNotNull);
    expect(decrypted!['text'], 'forward secret');
  });

  test('bidirectional Double Ratchet: both sides send and receive', () async {
    final aliceDevice = PublicDevice(
      deviceId: aliceIdentity.deviceId,
      signingKey: base64Encode((await aliceIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await aliceIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );
    final bobDevice = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final ab = await aliceCipher.encrypt('bob-user', bobDevice, {'text': 'hi bob'}, forwardSecret: true);
    final dAb = await bobCipher.decrypt('alice-user', aliceDevice, ab);
    expect(dAb!['text'], 'hi bob');

    final ba = await bobCipher.encrypt('alice-user', aliceDevice, {'text': 'hi alice'}, forwardSecret: true);
    final dBa = await aliceCipher.decrypt('bob-user', bobDevice, ba);
    expect(dBa!['text'], 'hi alice');

    final ab2 = await aliceCipher.encrypt('bob-user', bobDevice, {'text': 'again'}, forwardSecret: true);
    final dAb2 = await bobCipher.decrypt('alice-user', aliceDevice, ab2);
    expect(dAb2!['text'], 'again');
  });

  test('fallback to v1 when peer has proto < 2', () async {
    final bobDeviceV1 = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
    );

    final message = {'text': 'legacy'};
    final encrypted = await aliceCipher.encrypt('bob-user', bobDeviceV1, message, forwardSecret: true);
    expect(encrypted['v'], 1);

    final aliceDevice = PublicDevice(
      deviceId: aliceIdentity.deviceId,
      signingKey: base64Encode((await aliceIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await aliceIdentity.encryptionPair.extractPublicKey()).bytes),
    );

    final noRatchetBob = MessageCipher(userId: 'bob-user', identity: bobIdentity);
    final decrypted = await noRatchetBob.decrypt('alice-user', aliceDevice, encrypted);
    expect(decrypted, isNotNull);
    expect(decrypted!['text'], 'legacy');
  });

  test('resetSession clears ratchet state and allows recovery', () async {
    final bobDevice = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );
    final aliceDevice = PublicDevice(
      deviceId: aliceIdentity.deviceId,
      signingKey: base64Encode((await aliceIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await aliceIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final p1 = await aliceCipher.encrypt('bob-user', bobDevice, {'text': 'before reset'}, forwardSecret: true);
    final d1 = await bobCipher.decrypt('alice-user', aliceDevice, p1);
    expect(d1, isNotNull);

    await bobCipher.resetSession('alice-user', aliceIdentity.deviceId);

    final p2 = await aliceCipher.encrypt('bob-user', bobDevice, {'text': 'after reset'}, forwardSecret: true);
    final d2 = await bobCipher.decrypt('alice-user', aliceDevice, p2);
    expect(d2, isNotNull);
    expect(d2!['text'], 'after reset');
  });

  test('v2 packet from wrong device is rejected', () async {
    final charlieIdentity = await DeviceIdentity.create(userId: 'charlie-user', masterPrivateKey: 'charlie-master-key', hardwareId: 'charlie-hw');
    final charlieStorage = MemoryRatchetStorage();
    final charlieRatchet = DoubleRatchetService(storage: charlieStorage, myDeviceId: charlieIdentity.deviceId, myIdentity: charlieIdentity.encryptionPair);
    final charlieCipher = MessageCipher(userId: 'charlie-user', identity: charlieIdentity, ratchet: charlieRatchet);

    final bobDevice = PublicDevice(
      deviceId: bobIdentity.deviceId,
      signingKey: base64Encode((await bobIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await bobIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final encrypted = await aliceCipher.encrypt('bob-user', bobDevice, {'text': 'to bob'}, forwardSecret: true);

    final charlieDevice = PublicDevice(
      deviceId: charlieIdentity.deviceId,
      signingKey: base64Encode((await charlieIdentity.signingPair.extractPublicKey()).bytes),
      encryptionKey: base64Encode((await charlieIdentity.encryptionPair.extractPublicKey()).bytes),
      proto: 2,
    );

    final decrypted = await charlieCipher.decrypt('alice-user', charlieDevice, encrypted);
    expect(decrypted, isNull);
  });
}
