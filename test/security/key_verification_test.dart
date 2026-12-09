import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nullpeer/features/security/services/key_verification_service.dart';

class MemoryPinStore implements PinStore {
  final Map<String, String> _pins = {};

  @override
  Future<String?> read(String userId) async => _pins[userId];

  @override
  Future<void> write(String userId, String key) async {
    _pins[userId] = key;
  }
}

void main() {
  late MemoryPinStore store;
  late SimpleKeyPair aliceSigning;
  late SimpleKeyPair bobSigning;
  final ed25519 = DartCryptography().ed25519();

  setUp(() async {
    store = MemoryPinStore();
    KeyVerificationService.pins = store;
    KeyVerificationService.keyChanged.value = null;
    aliceSigning = await ed25519.newKeyPair();
    bobSigning = await ed25519.newKeyPair();
  });

  Future<Map<String, dynamic>> signedDevice(SimpleKeyPair signingKey, Uint8List e2eKey) async {
    final sig = await ed25519.sign(e2eKey, keyPair: signingKey);
    return {
      'sign_pub_key': base64Encode((await signingKey.extractPublicKey()).bytes),
      'e2e_pub_key': base64Encode(e2eKey),
      'signature': base64Encode(sig.bytes),
    };
  }

  test('filterTrustedDevices pins key on first contact (TOFU)', () async {
    final e2e = Uint8List.fromList(List.generate(32, (i) => i));
    final device = await signedDevice(aliceSigning, e2e);

    final trusted = await KeyVerificationService.filterTrustedDevices('alice', [device]);

    expect(trusted.length, 1);
    expect(await store.read('alice'), isNotNull);
    expect(KeyVerificationService.keyChanged.value, isNull);
  });

  test('filterTrustedDevices rejects unsigned or invalid devices', () async {
    final e2e = Uint8List.fromList(List.generate(32, (i) => i));
    final device = await signedDevice(aliceSigning, e2e);

    final badSig = List<int>.from(base64Decode(device['signature'] as String));
    badSig[0] ^= 0xff;
    device['signature'] = base64Encode(badSig);

    final trusted = await KeyVerificationService.filterTrustedDevices('alice', [device]);

    expect(trusted.isEmpty, isTrue);
  });

  test('filterTrustedDevices detects key change and filters to pinned key', () async {
    final e2eAlice = Uint8List.fromList(List.generate(32, (i) => i));
    final deviceAlice = await signedDevice(aliceSigning, e2eAlice);

    final trusted1 = await KeyVerificationService.filterTrustedDevices('alice', [deviceAlice]);
    expect(trusted1.length, 1);

    final e2eBob = Uint8List.fromList(List.generate(32, (i) => i + 100));
    final deviceBob = await signedDevice(bobSigning, e2eBob);

    final trusted2 = await KeyVerificationService.filterTrustedDevices('alice', [deviceAlice, deviceBob]);

    expect(trusted2.length, 1);
    expect(trusted2.first['sign_pub_key'], deviceAlice['sign_pub_key']);
    expect(KeyVerificationService.keyChanged.value, 'alice');
  });

  test('acceptNewKey clears the pinned key and accepts the new one', () async {
    final e2eAlice = Uint8List.fromList(List.generate(32, (i) => i));
    final deviceAlice = await signedDevice(aliceSigning, e2eAlice);

    await KeyVerificationService.filterTrustedDevices('alice', [deviceAlice]);
    expect(KeyVerificationService.keyChanged.value, isNull);

    final e2eBob = Uint8List.fromList(List.generate(32, (i) => i + 100));
    final deviceBob = await signedDevice(bobSigning, e2eBob);
    await KeyVerificationService.filterTrustedDevices('alice', [deviceAlice, deviceBob]);
    expect(KeyVerificationService.keyChanged.value, 'alice');

    await KeyVerificationService.acceptNewKey('alice');
    expect(KeyVerificationService.keyChanged.value, isNull);

    final trusted = await KeyVerificationService.filterTrustedDevices('alice', [deviceBob]);
    expect(trusted.length, 1);
  });

  test('safetyNumber is symmetric and deterministic', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);

    await store.write('alice', aliceKey);
    await store.write('bob', bobKey);

    final codeFromAlice = await KeyVerificationService.safetyNumber(aliceKey, 'bob');
    final codeFromBob = await KeyVerificationService.safetyNumber(bobKey, 'alice');

    expect(codeFromAlice, isNotNull);
    expect(codeFromAlice, codeFromBob);
    expect(codeFromAlice!.split(' ').length, 6);
    expect(codeFromAlice, matches(RegExp(r'^\d{5}( \d{5}){5}$')));
  });

  test('safetyNumber returns null when contact key is unknown', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    expect(await KeyVerificationService.safetyNumber(aliceKey, 'unknown'), isNull);
  });

  test('markAsVerified and isVerified roundtrip', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);
    await store.write('bob', bobKey);

    expect(await KeyVerificationService.isVerified(aliceKey, 'bob'), isFalse);

    final marked = await KeyVerificationService.markAsVerified(aliceKey, 'bob');
    expect(marked, isTrue);
    expect(await KeyVerificationService.isVerified(aliceKey, 'bob'), isTrue);

    await KeyVerificationService.unmarkVerified('bob');
    expect(await KeyVerificationService.isVerified(aliceKey, 'bob'), isFalse);
  });

  test('isVerified becomes false when the contact key changes', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);
    await store.write('bob', bobKey);

    await KeyVerificationService.markAsVerified(aliceKey, 'bob');
    expect(await KeyVerificationService.isVerified(aliceKey, 'bob'), isTrue);

    final otherKey = Uint8List.fromList(List.generate(32, (i) => i + 50));
    await store.write('bob', base64Encode(otherKey));

    expect(await KeyVerificationService.isVerified(aliceKey, 'bob'), isFalse);
  });

  test('createAttestation and receiveAttestation roundtrip', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final charlieKey = base64Encode((await bobSigning.extractPublicKey()).bytes);

    await store.write('alice', aliceKey);

    final attestation = await KeyVerificationService.createAttestation(
      issuerId: 'alice',
      signingKey: aliceSigning,
      subjectId: 'charlie',
      subjectSignPubB64: charlieKey,
    );

    final accepted = await KeyVerificationService.receiveAttestation('alice', attestation, myId: 'bob');
    expect(accepted, isTrue);
    expect(await store.read('charlie'), charlieKey);
  });

  test('receiveAttestation rejects attestation from unknown issuer', () async {
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);

    final attestation = await KeyVerificationService.createAttestation(
      issuerId: 'alice',
      signingKey: aliceSigning,
      subjectId: 'bob',
      subjectSignPubB64: bobKey,
    );

    final accepted = await KeyVerificationService.receiveAttestation('alice', attestation, myId: 'bob');
    expect(accepted, isFalse);
  });

  test('receiveAttestation rejects relayed attestation (issuer != sender)', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);
    await store.write('alice', aliceKey);

    final attestation = await KeyVerificationService.createAttestation(
      issuerId: 'alice',
      signingKey: aliceSigning,
      subjectId: 'bob',
      subjectSignPubB64: bobKey,
    );

    final accepted = await KeyVerificationService.receiveAttestation('carol', attestation, myId: 'bob');
    expect(accepted, isFalse);
  });

  test('receiveAttestation stores pending key on mismatch', () async {
    final aliceKey = base64Encode((await aliceSigning.extractPublicKey()).bytes);
    final bobKey = base64Encode((await bobSigning.extractPublicKey()).bytes);
    await store.write('alice', aliceKey);

    final oldBobKey = Uint8List.fromList(List.generate(32, (i) => i + 200));
    await store.write('bob', base64Encode(oldBobKey));

    final attestation = await KeyVerificationService.createAttestation(
      issuerId: 'alice',
      signingKey: aliceSigning,
      subjectId: 'bob',
      subjectSignPubB64: bobKey,
    );

    final accepted = await KeyVerificationService.receiveAttestation('alice', attestation, myId: 'charlie');
    expect(accepted, isFalse);
    expect(await store.read('pending_bob'), bobKey);
    expect(KeyVerificationService.keyChanged.value, 'bob');
  });
}
