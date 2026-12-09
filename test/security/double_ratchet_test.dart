import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';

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

class DoubleRatchetTest {
  static final _crypto = DartCryptography();
  static final _x25519 = _crypto.x25519();

  static Future<SimpleKeyPair> newIdentity() async => await _x25519.newKeyPair();

  static DoubleRatchetService makeService(MemoryRatchetStorage storage, String deviceId, SimpleKeyPair identity) =>
      DoubleRatchetService(storage: storage, myDeviceId: deviceId, myIdentity: identity);
}

void main() {
  late MemoryRatchetStorage aliceStorage;
  late MemoryRatchetStorage bobStorage;
  late SimpleKeyPair aliceIdentity;
  late SimpleKeyPair bobIdentity;
  late DoubleRatchetService alice;
  late DoubleRatchetService bob;

  setUp(() async {
    aliceStorage = MemoryRatchetStorage();
    bobStorage = MemoryRatchetStorage();
    aliceIdentity = await DoubleRatchetTest.newIdentity();
    bobIdentity = await DoubleRatchetTest.newIdentity();
    alice = DoubleRatchetTest.makeService(aliceStorage, 'alice-dev', aliceIdentity);
    bob = DoubleRatchetTest.makeService(bobStorage, 'bob-dev', bobIdentity);
  });

  test('encrypt/decrypt roundtrip: Alice sends, Bob receives', () async {
    final plaintext = utf8.encode('Hello Bob!');
    final packet = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: plaintext,
    );

    final decrypted = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packet);

    expect(decrypted, isNotNull);
    expect(utf8.decode(decrypted!), 'Hello Bob!');
  });

  test('multiple messages: keys ratchet forward', () async {
    final messages = ['msg 1', 'msg 2', 'msg 3'];
    final packets = <Map<String, dynamic>>[];

    for (final msg in messages) {
      final packet = await alice.encrypt(
        peerUserId: 'bob-user',
        peerDeviceId: 'bob-dev',
        peerIdentity: await bobIdentity.extractPublicKey(),
        plaintext: utf8.encode(msg),
      );
      packets.add(packet);
    }

    for (var i = 0; i < messages.length; i++) {
      final decrypted = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packets[i]);
      expect(decrypted, isNotNull);
      expect(utf8.decode(decrypted!), messages[i]);
    }
  });

  test('out-of-order delivery: skip keys are stored and recovered', () async {
    final msg1 = utf8.encode('first');
    final msg2 = utf8.encode('second');
    final msg3 = utf8.encode('third');

    final p1 = await alice.encrypt(peerUserId: 'bob-user', peerDeviceId: 'bob-dev', peerIdentity: await bobIdentity.extractPublicKey(), plaintext: msg1);
    final p2 = await alice.encrypt(peerUserId: 'bob-user', peerDeviceId: 'bob-dev', peerIdentity: await bobIdentity.extractPublicKey(), plaintext: msg2);
    final p3 = await alice.encrypt(peerUserId: 'bob-user', peerDeviceId: 'bob-dev', peerIdentity: await bobIdentity.extractPublicKey(), plaintext: msg3);

    final d1 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: p1);
    expect(utf8.decode(d1!), 'first');

    final d3 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: p3);
    expect(utf8.decode(d3!), 'third');

    final d2 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: p2);
    expect(utf8.decode(d2!), 'second');
  });

  test('tampered ciphertext is rejected', () async {
    final plaintext = utf8.encode('secret');
    final packet = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: plaintext,
    );

    final ct = base64Decode(packet['ct'] as String);
    ct[0] ^= 0xFF;
    packet['ct'] = base64Encode(ct);

    final decrypted = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packet);
    expect(decrypted, isNull);
  });

  test('wrong recipient is rejected', () async {
    final plaintext = utf8.encode('to bob');
    final packet = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: plaintext,
    );

    packet['to_dev'] = 'charlie-dev';

    final decrypted = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packet);
    expect(decrypted, isNull);
  });

  test('bidirectional: both sides can send and receive', () async {
    final ab = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: utf8.encode('hi bob'),
    );
    final dAb = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: ab);
    expect(utf8.decode(dAb!), 'hi bob');

    final ba = await bob.encrypt(
      peerUserId: 'alice-user',
      peerDeviceId: 'alice-dev',
      peerIdentity: await aliceIdentity.extractPublicKey(),
      plaintext: utf8.encode('hi alice'),
    );
    final dBa = await alice.decrypt(peerUserId: 'bob-user', peerIdentity: await bobIdentity.extractPublicKey(), packet: ba);
    expect(utf8.decode(dBa!), 'hi alice');

    final ab2 = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: utf8.encode('again'),
    );
    final dAb2 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: ab2);
    expect(utf8.decode(dAb2!), 'again');
  });

  test('reset clears sessions but init allows recovery', () async {
    final plaintext = utf8.encode('before reset');
    final packet = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: plaintext,
    );

    final d1 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packet);
    expect(d1, isNotNull);

    await bob.reset('alice-user', 'alice-dev');

    final p2 = await alice.encrypt(
      peerUserId: 'bob-user',
      peerDeviceId: 'bob-dev',
      peerIdentity: await bobIdentity.extractPublicKey(),
      plaintext: utf8.encode('after reset'),
    );
    final d2 = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: p2);
    expect(d2, isNotNull);
    expect(utf8.decode(d2!), 'after reset');
  });

  test('concurrent encrypts from same service keep state consistent', () async {
    final futures = <Future<Map<String, dynamic>>>[];
    for (var i = 0; i < 10; i++) {
      futures.add(
        alice.encrypt(peerUserId: 'bob-user', peerDeviceId: 'bob-dev', peerIdentity: await bobIdentity.extractPublicKey(), plaintext: utf8.encode('msg $i')),
      );
    }
    final packets = await Future.wait(futures);

    for (var i = 0; i < 10; i++) {
      final d = await bob.decrypt(peerUserId: 'alice-user', peerIdentity: await aliceIdentity.extractPublicKey(), packet: packets[i]);
      expect(d, isNotNull);
      expect(utf8.decode(d!), 'msg $i');
    }
  });
}
