import 'dart:convert';

import 'package:nullpeer/core/crypto/identity.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/security/services/double_ratchet_service.dart';
import 'package:nullpeer/features/security/services/ratchet_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/loopback.dart';
import 'chat_test.dart' show Directory, TestUser, settle;

void main() {
  late TestUser alice;
  late TestUser bob;
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;
  late Map<String, PeerTransport> transports;

  PeerTransport transport(TestUser user, MessageCipher cipher) => transports.putIfAbsent(
    user.id,
    () => PeerTransport(
      userId: user.id,
      relay: hub.join(user.id, user.identity.deviceId),
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: cipher,
      connector: LoopbackConnector(network),
      ice: () async => const IceConfig(),
    ),
  );

  MessageCipher cipher(TestUser user, JsonStore? store) => MessageCipher(
    userId: user.id,
    identity: user.identity,
    ratchet: store == null
        ? null
        : DoubleRatchetService(storage: StoredRatchetSessions(store), myDeviceId: user.identity.deviceId, myIdentity: user.identity.encryptionPair),
  );

  Future<ChatService> chat(TestUser user, {JsonStore? store, Duration retryEvery = const Duration(seconds: 20)}) async {
    final sealing = cipher(user, store);
    final link = transport(user, sealing);
    final service = ChatService(
      userId: user.id,
      transport: link,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: sealing,
      history: MemoryChatHistory(),
      linkOpen: link.linkOpen,
      wake: link.wake,
      retryEvery: retryEvery,
    );
    await service.start();
    return service;
  }

  Future<void> settleAll() async {
    for (var round = 0; round < 4; round++) {
      await settle();
    }
  }

  Map<String, dynamic> sessionsIn(MemoryJsonStore store, String peerKey) => (store.stored[peerKey] as Map)['sessions'] as Map<String, dynamic>;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    alice = await TestUser.create('alice');
    bob = await TestUser.create('bob');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
    transports = {};
  });

  test('messages between two ratchet devices use a session in both directions', () async {
    final aliceStore = MemoryJsonStore();
    final bobStore = MemoryJsonStore();
    final aliceChat = await chat(alice, store: aliceStore);
    final bobChat = await chat(bob, store: bobStore);
    await aliceChat.send('bob', 'first');
    await settleAll();
    expect(bobChat.conversations['alice']!.single.text, 'first');
    expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
    await bobChat.send('alice', 'reply');
    await settleAll();
    expect(aliceChat.conversations['bob']!.map((message) => message.text), ['first', 'reply']);
    expect(sessionsIn(aliceStore, DoubleRatchetService.peerKeyOf('bob', bob.identity.deviceId)), isNotEmpty);
    expect(sessionsIn(bobStore, DoubleRatchetService.peerKeyOf('alice', alice.identity.deviceId)), isNotEmpty);
  });

  test('a device that lost its sessions asks for a reset and still gets the message', () async {
    final aliceStore = MemoryJsonStore();
    final aliceChat = await chat(alice, store: aliceStore);
    final bobStore = MemoryJsonStore();
    final bobChat = await chat(bob, store: bobStore);
    await aliceChat.send('bob', 'before');
    await settleAll();
    await bobChat.send('alice', 'ack the session');
    await settleAll();
    expect(bobChat.conversations['alice']!.first.text, 'before');

    final bobKey = DoubleRatchetService.peerKeyOf('bob', bob.identity.deviceId);
    final before = (aliceStore.stored[bobKey] as Map)['active'];
    await bobChat.dispose();
    bobStore.stored = const {};
    final restored = await chat(bob, store: bobStore);
    await aliceChat.send('bob', 'after');
    await settleAll();
    expect(restored.conversations['alice']?.map((message) => message.text), contains('after'));
    expect(aliceChat.conversations['bob']!.firstWhere((message) => message.text == 'after').status, DeliveryStatus.delivered);
    expect((aliceStore.stored[bobKey] as Map)['active'], isNot(before));
  });

  test('a session that no longer decrypts heals itself and the messages still arrive', () async {
    final aliceStore = MemoryJsonStore();
    final aliceChat = await chat(alice, store: aliceStore);
    final bobStore = MemoryJsonStore();
    final bobChat = await chat(bob, store: bobStore);
    await aliceChat.send('bob', 'before');
    await settleAll();
    await bobChat.send('alice', 'ack the session');
    await settleAll();
    expect(bobChat.conversations['alice']!.first.text, 'before');

    final aliceKey = DoubleRatchetService.peerKeyOf('alice', alice.identity.deviceId);
    final record = jsonDecode(jsonEncode(bobStore.stored[aliceKey])) as Map<String, dynamic>;
    for (final session in (record['sessions'] as Map).values) {
      (session as Map)['rk'] = base64Encode(List.filled(32, 7));
      session['ckr'] = base64Encode(List.filled(32, 9));
      session['dhr'] = base64Encode(List.filled(32, 3));
    }
    await bobChat.dispose();
    bobStore.stored = {...bobStore.stored, aliceKey: record};
    final restored = await chat(bob, store: bobStore);

    await aliceChat.send('bob', 'one');
    await aliceChat.send('bob', 'two');
    for (var round = 0; round < 60 && !(restored.conversations['alice']?.any((message) => message.text == 'two') ?? false); round++) {
      await settle();
    }
    expect(restored.conversations['alice']!.map((message) => message.text), containsAll(['one', 'two']));
  });

  test('retries while the other device is offline do not use up the session, so the message decrypts when it returns', () async {
    final aliceStore = MemoryJsonStore();
    final aliceChat = await chat(alice, store: aliceStore, retryEvery: const Duration(milliseconds: 20));
    final bobStore = MemoryJsonStore();
    final bobChat = await chat(bob, store: bobStore);
    await aliceChat.send('bob', 'before');
    await settleAll();
    await bobChat.send('alice', 'ack the session');
    await settleAll();
    final bobKey = DoubleRatchetService.peerKeyOf('bob', bob.identity.deviceId);
    int sentCount() =>
        ((aliceStore.stored[bobKey] as Map)['sessions'] as Map).values.map((session) => (session as Map)['ns'] as int).reduce((a, b) => a > b ? a : b);

    await bobChat.dispose();
    await transports.remove('bob')!.dispose();
    await settleAll();
    final before = sentCount();
    await aliceChat.send('bob', 'while away');
    for (var round = 0; round < 20; round++) {
      await settle();
    }
    expect(sentCount() - before, lessThanOrEqualTo(1));

    final back = await chat(bob, store: bobStore);
    transports['bob']!.reach('alice');
    for (var round = 0; round < 60 && !(back.conversations['alice']?.any((message) => message.text == 'while away') ?? false); round++) {
      await settle();
    }
    expect(back.conversations['alice']!.map((message) => message.text), contains('while away'));
  });

  test('a protocol claim without the device signature falls back to v1 and still delivers', () async {
    final keys = await bob.keysJson();
    for (final device in (keys['devices'] as List).cast<Map<String, dynamic>>()) {
      device['signature'] = await bob.master.sign(
        DeviceIdentity.registrationMessage('bob', device['device_id'] as String, device['signing_key'] as String, device['encryption_key'] as String),
      );
      device['protocol'] = 2;
    }
    directory.keys['bob'] = keys;
    final aliceStore = MemoryJsonStore();
    final aliceChat = await chat(alice, store: aliceStore);
    final bobChat = await chat(bob);
    await aliceChat.send('bob', 'plain');
    await settleAll();
    expect(bobChat.conversations['alice']!.single.text, 'plain');
    expect(aliceStore.stored, isEmpty);
  });

  test('a replayed packet is refused without being taken for a lost session', () async {
    final aliceEngine = DoubleRatchetService(
      storage: StoredRatchetSessions(MemoryJsonStore()),
      myDeviceId: alice.identity.deviceId,
      myIdentity: alice.identity.encryptionPair,
    );
    final bobEngine = DoubleRatchetService(
      storage: StoredRatchetSessions(MemoryJsonStore()),
      myDeviceId: bob.identity.deviceId,
      myIdentity: bob.identity.encryptionPair,
    );
    final packet = await aliceEngine.encrypt(
      peerUserId: 'bob',
      peerDeviceId: bob.identity.deviceId,
      peerIdentity: await bob.identity.encryptionPair.extractPublicKey(),
      plaintext: [1, 2, 3],
    );
    final aliceKey = await alice.identity.encryptionPair.extractPublicKey();
    expect(await bobEngine.decrypt(peerUserId: 'alice', peerIdentity: aliceKey, packet: packet), [1, 2, 3]);
    expect(await bobEngine.decrypt(peerUserId: 'alice', peerIdentity: aliceKey, packet: packet), isNull);
    expect(await bobEngine.lostSession(peerUserId: 'alice', packet: {...packet}..remove('init')), isFalse);
    expect(await bobEngine.lostSession(peerUserId: 'alice', packet: {...packet, 'sid': 'unknown'}..remove('init')), isTrue);
  });

  test('a new identity key for the peer starts a new session', () async {
    final store = MemoryJsonStore();
    final engine = DoubleRatchetService(storage: StoredRatchetSessions(store), myDeviceId: alice.identity.deviceId, myIdentity: alice.identity.encryptionPair);
    final first = await engine.encrypt(
      peerUserId: 'bob',
      peerDeviceId: bob.identity.deviceId,
      peerIdentity: await bob.identity.encryptionPair.extractPublicKey(),
      plaintext: [1],
    );
    final replaced = await TestUser.create('bob');
    final second = await engine.encrypt(
      peerUserId: 'bob',
      peerDeviceId: bob.identity.deviceId,
      peerIdentity: await replaced.identity.encryptionPair.extractPublicKey(),
      plaintext: [2],
    );
    expect(second['sid'], isNot(first['sid']));
    expect(second['init'], isNotNull);
  });
}
