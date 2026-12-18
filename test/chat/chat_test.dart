import 'dart:async';
import 'dart:convert';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/crypto/identity.dart';
import 'package:nullpeer/core/crypto/master_key.dart';
import 'package:nullpeer/core/realtime/realtime_client.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/profile/profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestUser {
  TestUser._(this.id, this.master, this.identity, this.devices);

  final String id;
  final MasterKey master;
  final DeviceIdentity identity;
  final List<DeviceIdentity> devices;

  static Future<TestUser> create(String id) async {
    final master = MasterKey.generate();
    final identity = await DeviceIdentity.create(userId: id, masterPrivateKey: master.privateKey, hardwareId: 'lin_$id');
    return TestUser._(id, master, identity, [identity]);
  }

  Future<TestUser> addDevice(String hardwareId) async {
    final identity = await DeviceIdentity.create(userId: id, masterPrivateKey: master.privateKey, hardwareId: hardwareId);
    devices.add(identity);
    return TestUser._(id, master, identity, devices);
  }

  Future<Map<String, dynamic>> keysJson({MasterKey? signer}) async {
    final authority = signer ?? master;
    return {
      'user_id': id,
      'master_public_key': await master.publicKey(),
      'devices': [
        for (final device in devices)
          {
            'device_id': device.deviceId,
            'signing_key': await device.signingPublicKey(),
            'encryption_key': await device.encryptionPublicKey(),
            'signature': await authority.sign(
              DeviceIdentity.protocolRegistrationMessage(id, device.deviceId, await device.signingPublicKey(), await device.encryptionPublicKey(), 2),
            ),
            'protocol': 2,
          },
      ],
    };
  }
}

class Directory {
  final Map<String, Map<String, dynamic>> keys = {};

  ApiClient client() => ApiClient(
    'http://test',
    client: MockClient((request) async {
      final id = request.url.pathSegments.last;
      final body = keys[id];
      return body == null ? http.Response('{"error_code":"ERR_USER_NOT_FOUND"}', 404) : http.Response(jsonEncode(body), 200);
    }),
  );
}

class FakeTransport implements RealtimeTransport {
  final events$ = StreamController<RealtimeEvent>.broadcast();
  final status$ = StreamController<RealtimeStatus>.broadcast();
  final sent = <RealtimeEvent>[];
  bool connected = true;

  @override
  Stream<RealtimeEvent> get events => events$.stream;

  @override
  Stream<RealtimeStatus> get statusChanges => status$.stream;

  @override
  bool get isConnected => connected;

  @override
  bool send(String type, {String targetId = '', String targetDeviceId = '', Object? payload}) {
    if (!connected) return false;
    sent.add(RealtimeEvent(type: type, targetId: targetId, targetDeviceId: targetDeviceId, payload: payload));
    return true;
  }

  @override
  void setPresence(String value) => send('set_status', payload: {'status': value});

  final reached = <String>[];

  @override
  void reach(String userId, {bool retry = false}) => reached.add(userId);
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  late TestUser alice;
  late TestUser bob;
  late Directory directory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    alice = await TestUser.create('alice');
    bob = await TestUser.create('bob');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson();
  });

  group('MessageCipher', () {
    test('only the intended device can decrypt and tampering is rejected', () async {
      final aliceCipher = MessageCipher(userId: 'alice', identity: alice.identity);
      final bobCipher = MessageCipher(userId: 'bob', identity: bob.identity);
      final bobDevice = PublicDevice(
        deviceId: bob.identity.deviceId,
        signingKey: await bob.identity.signingPublicKey(),
        encryptionKey: await bob.identity.encryptionPublicKey(),
      );
      final aliceDevice = PublicDevice(
        deviceId: alice.identity.deviceId,
        signingKey: await alice.identity.signingPublicKey(),
        encryptionKey: await alice.identity.encryptionPublicKey(),
      );
      final sealed = await aliceCipher.encrypt('bob', bobDevice, {'id': 'm1', 'text': 'hi there'});
      expect(jsonEncode(sealed), isNot(contains('hi there')));
      expect(await bobCipher.decrypt('alice', aliceDevice, sealed), {'id': 'm1', 'text': 'hi there'});
      final eve = await TestUser.create('eve');
      final eveCipher = MessageCipher(userId: 'bob', identity: eve.identity);
      expect(await eveCipher.decrypt('alice', aliceDevice, sealed), isNull);
      final tampered = Map<String, dynamic>.from(sealed);
      final bytes = base64Decode(tampered['ciphertext'] as String);
      bytes[20] ^= 1;
      tampered['ciphertext'] = base64Encode(bytes);
      expect(await bobCipher.decrypt('alice', aliceDevice, tampered), isNull);
      expect(await bobCipher.decrypt('mallory', aliceDevice, sealed), isNull);
      expect(await bobCipher.decrypt('alice', aliceDevice, {'v': 9}), isNull);
    });
  });

  group('KeyDirectory', () {
    test('drops devices that are not attested by the master key', () async {
      final forger = MasterKey.generate();
      directory.keys['bob'] = await bob.keysJson(signer: forger);
      final keys = await KeyDirectory(directory.client(), ownerId: 'alice').keysFor('bob');
      expect(keys.devices, isEmpty);
    });

    test('pins master keys and reports identity changes', () async {
      final keys = KeyDirectory(directory.client(), ownerId: 'alice');
      await keys.keysFor('bob');
      final impostor = await TestUser.create('bob');
      directory.keys['bob'] = await impostor.keysJson();
      await expectLater(keys.keysFor('bob', refresh: true), throwsA(isA<IdentityChangedException>()));
      await keys.trustCurrentIdentity('bob');
      expect((await keys.keysFor('bob')).masterPublicKey, await impostor.master.publicKey());
    });
  });

  group('ChatService', () {
    Future<(ChatService, FakeTransport)> service(TestUser user) async {
      final transport = FakeTransport();
      final chat = ChatService(
        userId: user.id,
        transport: transport,
        keys: KeyDirectory(directory.client(), ownerId: user.id),
        cipher: MessageCipher(userId: user.id, identity: user.identity),
        history: MemoryChatHistory(),
      );
      await chat.start();
      return (chat, transport);
    }

    RealtimeEvent deliver(RealtimeEvent event, String sender, String senderDevice) => RealtimeEvent(
      type: event.type,
      senderId: sender,
      senderDeviceId: senderDevice,
      targetId: event.targetId,
      targetDeviceId: event.targetDeviceId,
      payload: event.payload,
    );

    test('sends encrypted messages, receives them and confirms delivery', () async {
      final (aliceChat, aliceTransport) = await service(alice);
      final (bobChat, bobTransport) = await service(bob);
      await aliceChat.send('bob', '  hello bob  ');
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      expect(outgoing.targetDeviceId, bob.identity.deviceId);
      expect(jsonEncode(outgoing.payload), isNot(contains('hello')));
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.sent);
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      final received = bobChat.conversations['alice']!.single;
      expect(received.text, 'hello bob');
      expect(bobChat.unread['alice'], 1);
      final ack = bobTransport.sent.where((event) => event.type == 'message_ack').single;
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.conversations['alice'], hasLength(1));
      aliceTransport.events$.add(deliver(ack, 'bob', bob.identity.deviceId));
      await settle();
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
      bobChat.openConversation('alice');
      expect(bobChat.unread['alice'], isNull);
    });

    test('queues messages while offline and flushes them on reconnect', () async {
      final (aliceChat, transport) = await service(alice);
      transport.connected = false;
      await aliceChat.send('bob', 'later');
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.pending);
      transport.connected = true;
      transport.status$.add(RealtimeStatus.connected);
      await settle();
      expect(transport.sent.where((event) => event.type == 'message'), hasLength(1));
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.sent);
    });

    test('ignores forged messages and copies from other users', () async {
      final (bobChat, transport) = await service(bob);
      final eve = await TestUser.create('eve');
      directory.keys['eve'] = await eve.keysJson();
      final eveCipher = MessageCipher(userId: 'eve', identity: eve.identity);
      final bobDevice = PublicDevice(
        deviceId: bob.identity.deviceId,
        signingKey: await bob.identity.signingPublicKey(),
        encryptionKey: await bob.identity.encryptionPublicKey(),
      );
      final payload = await eveCipher.encrypt('bob', bobDevice, {'id': 'x', 'text': 'spoof', 'sent_at': 1, 'conversation': 'bob'});
      transport.events$
        ..add(RealtimeEvent(type: 'message', senderId: 'alice', senderDeviceId: eve.identity.deviceId, payload: payload))
        ..add(RealtimeEvent(type: 'message_copy', senderId: 'eve', senderDeviceId: eve.identity.deviceId, payload: payload));
      await settle();
      expect(bobChat.conversations, isEmpty);
    });

    test('tracks presence snapshots and pending hints', () async {
      final (chat, transport) = await service(alice);
      transport.events$
        ..add(
          const RealtimeEvent(
            type: 'presence_snapshot',
            payload: {
              'statuses': {'bob': 'busy'},
            },
          ),
        )
        ..add(
          const RealtimeEvent(
            type: 'pending_hints',
            payload: [
              {'sender_id': 'bob', 'kind': 'message', 'count': 3},
            ],
          ),
        );
      await settle();
      expect(chat.presence['bob']!.name, 'busy');
      expect(chat.unread['bob'], 3);
    });
  });

  group('ChatService state', () {
    Future<(ChatService, FakeTransport, MemoryChatHistory)> service(TestUser user) async {
      final transport = FakeTransport();
      final history = MemoryChatHistory();
      final chat = ChatService(
        userId: user.id,
        transport: transport,
        keys: KeyDirectory(directory.client(), ownerId: user.id),
        cipher: MessageCipher(userId: user.id, identity: user.identity),
        history: history,
      );
      await chat.start();
      return (chat, transport, history);
    }

    RealtimeEvent deliver(RealtimeEvent event, String sender, String senderDevice) => RealtimeEvent(
      type: event.type,
      senderId: sender,
      senderDeviceId: senderDevice,
      targetId: event.targetId,
      targetDeviceId: event.targetDeviceId,
      payload: event.payload,
    );

    test('when friends connect, each gets back the messages the other wrote and it lost, and nobody can write in the other\'s name', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      ChatMessage message(String id, String sender, int at) =>
          ChatMessage(id: id, text: 'text $id', sentAt: at, senderId: sender, status: DeliveryStatus.delivered);
      aliceChat.restore({
        'bob': [message('a1', 'alice', 1), message('b1', 'bob', 2)],
      }, const {});
      bobChat.restore({
        'alice': [message('b1', 'bob', 2), message('b2', 'bob', 3), message('a9', 'alice', 4)],
      }, const {});
      const syncTypes = {'peer_sync_digest', 'peer_sync_ids', 'peer_sync_messages'};
      Future<void> exchange() async {
        for (var round = 0; round < 6; round++) {
          final fromAlice = aliceTransport.sent.where((event) => syncTypes.contains(event.type)).toList();
          final fromBob = bobTransport.sent.where((event) => syncTypes.contains(event.type)).toList();
          aliceTransport.sent.removeWhere((event) => syncTypes.contains(event.type));
          bobTransport.sent.removeWhere((event) => syncTypes.contains(event.type));
          for (final event in fromAlice) {
            bobTransport.events$.add(deliver(event, 'alice', alice.identity.deviceId));
          }
          for (final event in fromBob) {
            aliceTransport.events$.add(deliver(event, 'bob', bob.identity.deviceId));
          }
          await settle();
        }
      }

      aliceTransport.events$.add(RealtimeEvent(type: 'peer_ready', senderId: 'bob', senderDeviceId: bob.identity.deviceId));
      bobTransport.events$.add(RealtimeEvent(type: 'peer_ready', senderId: 'alice', senderDeviceId: alice.identity.deviceId));
      await settle();
      await exchange();
      expect(aliceChat.conversations['bob']!.map((message) => message.id).toSet(), {'a1', 'b1', 'b2'});
      expect(bobChat.conversations['alice']!.map((message) => message.id).toSet(), {'a1', 'a9', 'b1', 'b2'});
      expect(bobChat.conversations['alice']!.firstWhere((message) => message.id == 'a1').senderId, 'alice');

      final forged = ChatMessage(id: 'f1', text: 'I never said this', sentAt: 9, senderId: 'alice', status: DeliveryStatus.delivered);
      final device = await KeyDirectory(directory.client(), ownerId: bob.id).device('alice', alice.identity.deviceId);
      final sealed = await MessageCipher(userId: bob.id, identity: bob.identity).encrypt('alice', device!, {
        'messages': [forged.toJson()],
      });
      aliceTransport.events$.add(RealtimeEvent(type: 'peer_sync_messages', senderId: 'bob', senderDeviceId: bob.identity.deviceId, payload: sealed));
      await settle();
      expect(aliceChat.conversations['bob']!.any((message) => message.id == 'f1'), isFalse);
    });

    test('messages that have not reached the friend are retried until they do, without holding others back', () async {
      final transport = FakeTransport();
      final chat = ChatService(
        userId: alice.id,
        transport: transport,
        keys: KeyDirectory(directory.client(), ownerId: alice.id),
        cipher: MessageCipher(userId: alice.id, identity: alice.identity),
        history: MemoryChatHistory(),
        retryEvery: const Duration(milliseconds: 40),
      );
      await chat.start();
      await chat.send('bob', 'are you there?');
      await chat.send('ghost', 'nobody home');
      int toBob() => transport.sent.where((event) => event.type == 'message' && event.targetId == 'bob').length;
      Future<void> until(bool Function() done) async {
        for (var waited = 0; !done() && waited < 5000; waited += 20) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      await until(() => toBob() > 2);
      expect(toBob(), greaterThan(2));
      expect(transport.reached, contains('bob'));
      final message = transport.sent.firstWhere((event) => event.type == 'message' && event.targetId == 'bob');
      expect(message.targetDeviceId, bob.identity.deviceId);
      final id = chat.conversations['bob']!.single.id;
      transport.events$.add(RealtimeEvent(type: 'message_ack', senderId: 'bob', senderDeviceId: bob.identity.deviceId, payload: {'id': id}));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final settled = toBob();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(toBob(), settled);
      await chat.dispose();
    });

    test('a new friend gets fresh keys and a connection at once, so waiting messages go out', () async {
      final transport = FakeTransport();
      final keys = KeyDirectory(directory.client(), ownerId: alice.id);
      final chat = ChatService(
        userId: alice.id,
        transport: transport,
        keys: keys,
        cipher: MessageCipher(userId: alice.id, identity: alice.identity),
        history: MemoryChatHistory(),
      );
      await chat.start();
      expect((await keys.keysFor('bob')).devices, hasLength(1));
      final phone = await bob.addDevice('and_bob');
      directory.keys['bob'] = await bob.keysJson();
      transport.events$.add(RealtimeEvent(type: 'friend_accepted', payload: {'user_id': 'bob'}));
      await settle();
      expect((await keys.keysFor('bob')).device(phone.identity.deviceId), isNotNull);
      expect(transport.reached, contains('bob'));
      expect(transport.sent.map((event) => event.type), contains('sync_presence'));
      transport.events$.add(RealtimeEvent(type: 'friend_request', payload: {'user_id': 'carol'}));
      transport.events$.add(RealtimeEvent(type: 'friend_request', payload: {'user_id': alice.id}));
      await settle();
      expect(transport.reached, isNot(contains(alice.id)));
    });

    test('read receipts follow the setting and mark sent messages as read', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      await aliceChat.send('bob', 'are you there?');
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      bobChat.readReceipts = false;
      bobChat.openConversation('alice');
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), isEmpty);
      bobChat.readReceipts = true;
      await aliceChat.send('bob', 'hello?');
      final second = aliceTransport.sent.where((event) => event.type == 'message').last;
      bobTransport.events$.add(deliver(second, 'alice', alice.identity.deviceId));
      await settle();
      final read = bobTransport.sent.where((event) => event.type == 'message_read').single;
      aliceTransport.events$.add(deliver(read, 'bob', bob.identity.deviceId));
      await settle();
      expect(aliceChat.conversations['bob']!.last.status, DeliveryStatus.read);
    });

    test('a read receipt that could not be sent goes out once the sender is reachable again', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      bobChat.foreground = true;
      bobChat.openConversation('alice');
      await aliceChat.send('bob', 'did you see this?');
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      bobTransport.connected = false;
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), isEmpty);

      bobTransport.connected = true;
      bobTransport.events$.add(RealtimeEvent(type: 'peer_ready', senderId: 'alice', senderDeviceId: alice.identity.deviceId));
      await settle();
      final read = bobTransport.sent.where((event) => event.type == 'message_read').single;
      aliceTransport.events$.add(deliver(read, 'bob', bob.identity.deviceId));
      await settle();
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.read);

      bobTransport.events$.add(RealtimeEvent(type: 'peer_ready', senderId: 'alice', senderDeviceId: alice.identity.deviceId));
      await settle();
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), hasLength(2), reason: 'not confirmed yet, so a new link sends it again');

      final ack = aliceTransport.sent.where((event) => event.type == 'message_read_ack').first;
      bobTransport.events$.add(deliver(ack, 'alice', alice.identity.deviceId));
      await settle();
      bobTransport.events$.add(RealtimeEvent(type: 'peer_ready', senderId: 'alice', senderDeviceId: alice.identity.deviceId));
      await settle();
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), hasLength(2));
    });

    test('pins up to three chats, archives and persists the state', () async {
      final (chat, _, history) = await service(alice);
      expect(chat.setPinned(['a', 'b', 'c'], true), isTrue);
      expect(chat.setPinned(['d'], true), isFalse);
      expect(chat.pinned, ['a', 'b', 'c']);
      chat.setArchived(['b'], true);
      expect(chat.pinned, ['a', 'c']);
      expect(chat.archived, {'b'});
      await chat.dispose();
      final restored = await history.load();
      expect(restored.pinned, ['a', 'c']);
      expect(restored.archived, {'b'});
    });

    test('profiles are shared encrypted and older versions are ignored', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      await aliceChat.shareProfile(const Profile(displayName: 'Alice', note: 'hi', updatedAt: 10), ['bob']);
      final newer = aliceTransport.sent.where((event) => event.type == 'profile').single;
      expect(jsonEncode(newer.payload), isNot(contains('Alice')));
      bobTransport.events$.add(deliver(newer, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.profiles['alice']!.displayName, 'Alice');
      await aliceChat.shareProfile(const Profile(displayName: 'Old', updatedAt: 5), ['bob']);
      final older = aliceTransport.sent.where((event) => event.type == 'profile').last;
      bobTransport.events$.add(deliver(older, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.profiles['alice']!.displayName, 'Alice');
    });

    test('friend request notes are readable only by the recipient', () async {
      final (aliceChat, _, _) = await service(alice);
      final (bobChat, _, _) = await service(bob);
      final sealed = await aliceChat.sealRequestNote('bob', 'we met at the conference');
      expect(sealed, isNot(contains('conference')));
      expect(await bobChat.openRequestNote('alice', sealed), 'we met at the conference');
      expect(await aliceChat.openRequestNote('alice', sealed), isNull);
      expect(await bobChat.openRequestNote('alice', 'not json'), isNull);
    });

    test('attachments travel inside the encrypted message', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      final attachment = Attachment(
        blobId: 'c' * 32,
        key: base64Encode(List.filled(32, 7)),
        digest: 'd' * 64,
        name: 'notes.txt',
        mime: 'text/plain',
        size: 12,
        kind: AttachmentKind.file,
      );
      await aliceChat.send('bob', '', attachment: attachment);
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      expect(jsonEncode(outgoing.payload), isNot(contains('notes.txt')));
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.conversations['alice']!.single.attachment, attachment);
      await aliceChat.send('bob', '   ');
      expect(aliceTransport.sent.where((event) => event.type == 'message'), hasLength(1));
    });

    test('replies, reactions, edits and deletions sync through acknowledged operations', () async {
      final (aliceChat, aliceTransport, aliceHistory) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      Future<void> relay(FakeTransport from, String sender, TestUser device, FakeTransport to, String type) async {
        for (final event in from.sent.where((event) => event.type == type).toList()) {
          to.events$.add(deliver(event, sender, device.identity.deviceId));
        }
        from.sent.removeWhere((event) => event.type == type);
        await settle();
      }

      await aliceChat.send('bob', 'lunch at noon?');
      await relay(aliceTransport, 'alice', alice, bobTransport, 'message');
      final original = bobChat.conversations['alice']!.single;
      await bobChat.send(
        'alice',
        'sure',
        replyTo: ReplyReference(messageId: original.id, senderId: 'alice', snippet: original.text),
      );
      await relay(bobTransport, 'bob', bob, aliceTransport, 'message');
      final reply = aliceChat.conversations['bob']!.last;
      expect(reply.replyTo?.messageId, original.id);
      expect(reply.replyTo?.snippet, 'lunch at noon?');

      await bobChat.react('alice', original.id, '👍');
      expect(bobChat.conversations['alice']!.first.reactions, {
        '👍': ['bob'],
      });
      final reaction = bobTransport.sent.where((event) => event.type == 'reaction').single;
      expect(jsonEncode(reaction.payload), isNot(contains('👍')));
      await relay(bobTransport, 'bob', bob, aliceTransport, 'reaction');
      expect(aliceChat.conversations['bob']!.first.reactions['👍'], ['bob']);
      expect(bobChat.pendingOperations, 1);
      await relay(aliceTransport, 'alice', alice, bobTransport, 'op_ack');
      expect(bobChat.pendingOperations, 0);

      await aliceChat.edit('bob', original.id, 'lunch at one?');
      await relay(aliceTransport, 'alice', alice, bobTransport, 'message_edit');
      expect(bobChat.conversations['alice']!.first.text, 'lunch at one?');
      expect(bobChat.conversations['alice']!.first.edited, isTrue);

      await bobChat.edit('alice', original.id, 'hijacked');
      expect(bobChat.conversations['alice']!.first.text, 'lunch at one?');
      final forged = RealtimeEvent(
        type: 'message_delete',
        senderId: 'bob',
        senderDeviceId: bob.identity.deviceId,
        payload: await MessageCipher(userId: 'bob', identity: bob.identity).encrypt(
          'alice',
          (await KeyDirectory(directory.client(), ownerId: 'bob').keysFor('alice')).devices.single,
          {'op': 'x1', 'message_id': original.id, 'conversation': 'alice'},
        ),
      );
      aliceTransport.events$.add(forged);
      await settle();
      expect(aliceChat.conversations['bob']!.first.deleted, isFalse);

      await aliceChat.deleteForEveryone('bob', original.id);
      await relay(aliceTransport, 'alice', alice, bobTransport, 'message_delete');
      expect(bobChat.conversations['alice']!.first.deleted, isTrue);
      expect(bobChat.conversations['alice']!.first.text, isEmpty);
      await aliceChat.dispose();
      expect((await aliceHistory.load()).operations, hasLength(2));
    });

    test('view-once messages are stripped after opening and release the file', () async {
      final released = <String>[];
      final aliceTransport = FakeTransport();
      final aliceChat = ChatService(
        userId: alice.id,
        transport: aliceTransport,
        keys: KeyDirectory(directory.client(), ownerId: alice.id),
        cipher: MessageCipher(userId: alice.id, identity: alice.identity),
        history: MemoryChatHistory(),
        onAttachmentReleased: (attachment) async => released.add(attachment.blobId),
      );
      await aliceChat.start();
      final (bobChat, bobTransport, _) = await service(bob);
      final photo = Attachment(
        blobId: 'a' * 32,
        key: base64Encode(List.filled(32, 3)),
        digest: 'b' * 64,
        name: 'secret.jpg',
        mime: 'image/jpeg',
        size: 10,
        kind: AttachmentKind.image,
      );
      await aliceChat.send('bob', '', attachment: photo, viewOnce: true);
      expect(aliceTransport.sent.where((event) => event.type == 'message_copy'), isEmpty);
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      final received = bobChat.conversations['alice']!.single;
      expect(received.viewOnce, isTrue);
      expect(received.attachment, photo);

      await bobChat.markViewed('alice', received.id);
      final opened = bobChat.conversations['alice']!.single;
      expect(opened.viewed, isTrue);
      expect(opened.attachment, isNull);
      expect(bobTransport.sent.where((event) => event.type == 'once_viewed_copy'), isEmpty);
      final viewed = bobTransport.sent.where((event) => event.type == 'once_viewed').single;
      aliceTransport.events$.add(deliver(viewed, 'bob', bob.identity.deviceId));
      await settle();
      expect(aliceChat.conversations['bob']!.single.viewed, isTrue);
      expect(aliceChat.conversations['bob']!.single.attachment, isNull);
      expect(released, [photo.blobId]);

      await aliceChat.send(
        'bob',
        '',
        attachment: Attachment(
          blobId: 'c' * 32,
          key: base64Encode(List.filled(32, 4)),
          digest: 'd' * 64,
          name: 'notes.pdf',
          mime: 'application/pdf',
          size: 10,
          kind: AttachmentKind.file,
        ),
        viewOnce: true,
      );
      expect(aliceChat.conversations['bob']!.last.viewOnce, isFalse);
    });

    test('stickers and GIFs need an image and unknown content is rejected', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      final image = Attachment(
        blobId: 'e' * 32,
        key: base64Encode(List.filled(32, 5)),
        digest: 'f' * 64,
        name: 'sticker.png',
        mime: 'image/png',
        size: 10,
        kind: AttachmentKind.image,
      );
      final file = Attachment(
        blobId: 'c' * 32,
        key: base64Encode(List.filled(32, 4)),
        digest: 'd' * 64,
        name: 'notes.pdf',
        mime: 'application/pdf',
        size: 10,
        kind: AttachmentKind.file,
      );
      await aliceChat.send('bob', '', content: const StickerContent(builtin: 'ghost_wave'));
      await aliceChat.send('bob', '', attachment: image, content: const StickerContent());
      await aliceChat.send(
        'bob',
        '',
        attachment: image,
        content: const GifContent(title: 'Dance'),
      );
      await aliceChat.send('bob', '', content: const StickerContent());
      await aliceChat.send(
        'bob',
        '',
        attachment: file,
        content: const GifContent(title: 'Fake'),
      );
      expect(aliceChat.conversations['bob'], hasLength(3));
      for (final outgoing in aliceTransport.sent.where((event) => event.type == 'message')) {
        bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      }
      await settle();
      final received = bobChat.conversations['alice']!;
      expect((received[0].content! as StickerContent).builtin, 'ghost_wave');
      expect(received[1].content, isA<StickerContent>());
      expect(received[1].attachment, image);
      expect((received[2].content! as GifContent).title, 'Dance');

      Future<RealtimeEvent> forged(String id, Map<String, dynamic> body) async => RealtimeEvent(
        type: 'message',
        senderId: 'alice',
        senderDeviceId: alice.identity.deviceId,
        payload: await MessageCipher(userId: 'alice', identity: alice.identity).encrypt(
          'bob',
          (await KeyDirectory(directory.client(), ownerId: 'alice').keysFor('bob')).devices.single,
          {'id': id, 'text': '', 'sent_at': 5, ...body},
        ),
      );
      bobTransport.events$
        ..add(
          await forged('gif_without_image', {
            'content': {'type': 'gif', 'title': 'x'},
          }),
        )
        ..add(
          await forged('sticker_with_file', {
            'content': {'type': 'sticker'},
            'attachment': file.toJson(),
          }),
        )
        ..add(
          await forged('sticker_bad_id', {
            'content': {'type': 'sticker', 'builtin': '../../x'},
          }),
        );
      await settle();
      expect(bobChat.conversations['alice'], hasLength(3));
    });

    test('nicknames and mutes stay local, are cleaned, expire and survive a restart', () async {
      final transport = FakeTransport();
      final history = MemoryChatHistory();
      ChatService build() => ChatService(
        userId: 'alice',
        transport: transport,
        keys: KeyDirectory(directory.client(), ownerId: 'alice'),
        cipher: MessageCipher(userId: 'alice', identity: alice.identity),
        history: history,
      );
      final chat = build();
      await chat.start();
      var clock = DateTime(2026, 1, 1, 12);
      chat.now = () => clock;
      chat.setNickname('bob', '  Big\u202E   Boss\u0000 ${'x' * 60}');
      expect(chat.nicknames['bob'], startsWith('Big Boss '));
      expect(chat.nicknames['bob']!.runes.length, lessThanOrEqualTo(40));
      chat.mute('bob', messages: true, calls: false, duration: const Duration(hours: 1));
      chat.mute('carol', messages: true, calls: true);
      chat.mute('dave', messages: false, calls: false);
      expect(chat.muteOf('bob')?.messages, isTrue);
      expect(chat.mutes.keys, unorderedEquals(['bob', 'carol']));
      expect(transport.sent, isEmpty);
      clock = clock.add(const Duration(hours: 2));
      expect(chat.muteOf('bob'), isNull);
      expect(chat.mutes.keys, ['carol']);
      await chat.dispose();

      final restarted = build();
      await restarted.start();
      expect(restarted.nicknames['bob'], startsWith('Big Boss'));
      expect(restarted.muteOf('carol')?.calls, isTrue);
      restarted.setNickname('bob', '   ');
      restarted.unmute('carol');
      expect(restarted.nicknames, isEmpty);
      expect(restarted.mutes, isEmpty);
    });

    test('switching straight to another chat keeps the new one open when the old one closes', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      bobChat.openConversation('alice');
      bobChat.closeConversation('carol');
      await aliceChat.send('bob', 'still here');
      bobTransport.events$.add(deliver(aliceTransport.sent.where((event) => event.type == 'message').single, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.unread['alice'], isNull);
      bobChat.closeConversation('alice');
      expect(bobChat.activeConversation, isNull);
    });

    test('hints for the open chat add nothing, and a hinted message is counted once', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      bobChat.openConversation('alice');
      bobTransport.events$.add(
        const RealtimeEvent(
          type: 'pending_hints',
          payload: [
            {'sender_id': 'alice', 'kind': 'message', 'count': 1},
          ],
        ),
      );
      await settle();
      expect(bobChat.unread['alice'], isNull);
      bobChat.closeConversation('alice');
      bobTransport.events$.add(
        const RealtimeEvent(
          type: 'pending_hints',
          payload: [
            {'sender_id': 'alice', 'kind': 'message', 'count': 1},
          ],
        ),
      );
      await settle();
      expect(bobChat.unread['alice'], 1);
      await aliceChat.send('bob', 'sent while you were away');
      bobTransport.events$.add(deliver(aliceTransport.sent.where((event) => event.type == 'message').single, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.unread['alice'], 1);
    });

    test('a hint for a message this device already has is taken back when the message arrives again', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      await aliceChat.send('bob', 'already here');
      final message = aliceTransport.sent.where((event) => event.type == 'message').single;
      bobTransport.events$.add(deliver(message, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.unread['alice'], 1);
      bobTransport.events$.add(
        const RealtimeEvent(
          type: 'pending_hints',
          payload: [
            {'sender_id': 'alice', 'kind': 'message', 'count': 1},
          ],
        ),
      );
      await settle();
      expect(bobChat.unread['alice'], 2);
      bobTransport.events$.add(deliver(message, 'alice', alice.identity.deviceId));
      await settle();
      expect(bobChat.unread['alice'], 1);
    });

    test('messages arriving in the background are not marked read until the app returns', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      final incoming = <String>[];
      bobChat.incoming.listen((event) => incoming.add(event.$2.text));
      bobChat.openConversation('alice');
      bobChat.foreground = false;
      await aliceChat.send('bob', 'are you there?');
      bobTransport.events$.add(deliver(aliceTransport.sent.where((event) => event.type == 'message').single, 'alice', alice.identity.deviceId));
      await settle();
      expect(incoming, ['are you there?']);
      expect(bobChat.unread['alice'], 1);
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), isEmpty);
      bobChat.foreground = true;
      expect(bobChat.unread['alice'], isNull);
      expect(bobTransport.sent.where((event) => event.type == 'message_read'), hasLength(1));
    });

    test('live locations move with the sender, stop when ended and ignore anyone else', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = await aliceChat.send(
        'bob',
        '',
        content: LocationContent(latitude: -23.56, longitude: -46.65, label: 'Live', liveUntil: now + 3600000, updatedAt: now - 1000),
      );
      bobTransport.events$.add(deliver(aliceTransport.sent.where((event) => event.type == 'message').single, 'alice', alice.identity.deviceId));
      await settle();
      expect(id, isNotNull);

      await aliceChat.updateLocation('bob', id!, latitude: -23.57, longitude: -46.66, accuracy: 12);
      await aliceChat.updateLocation('bob', id, latitude: 91, longitude: 0);
      final updates = aliceTransport.sent.where((event) => event.type == 'location_update').toList();
      expect(updates, hasLength(1));
      bobTransport.events$.add(deliver(updates.single, 'alice', alice.identity.deviceId));
      await settle();
      var seen = bobChat.conversations['alice']!.single.content! as LocationContent;
      expect(seen.latitude, -23.57);
      expect(seen.accuracy, 12);
      expect(seen.liveAt(DateTime.now()), isTrue);

      await bobChat.updateLocation('alice', id, latitude: 0, longitude: 0);
      expect(bobTransport.sent.where((event) => event.type == 'location_update'), isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await aliceChat.updateLocation('bob', id, end: true);
      bobTransport.events$.add(deliver(aliceTransport.sent.where((event) => event.type == 'location_update').last, 'alice', alice.identity.deviceId));
      await settle();
      seen = bobChat.conversations['alice']!.single.content! as LocationContent;
      expect(seen.ended, isTrue);
      expect(seen.latitude, -23.57);
      expect(seen.liveAt(DateTime.now()), isFalse);
    });

    test('polls accept valid votes only and ignore votes embedded by the sender', () async {
      final (aliceChat, aliceTransport, _) = await service(alice);
      final (bobChat, bobTransport, _) = await service(bob);
      await aliceChat.send(
        'bob',
        '',
        content: const PollContent(question: 'Pizza?', options: ['Yes', 'No'], multiple: false),
      );
      final outgoing = aliceTransport.sent.where((event) => event.type == 'message').single;
      bobTransport.events$.add(deliver(outgoing, 'alice', alice.identity.deviceId));
      await settle();
      final poll = bobChat.conversations['alice']!.single;
      expect((poll.content! as PollContent).options, ['Yes', 'No']);

      await bobChat.vote('alice', poll.id, [0, 1]);
      expect(bobTransport.sent.where((event) => event.type == 'poll_vote'), isEmpty);
      await bobChat.vote('alice', poll.id, [1]);
      final vote = bobTransport.sent.where((event) => event.type == 'poll_vote').single;
      aliceTransport.events$.add(deliver(vote, 'bob', bob.identity.deviceId));
      await settle();
      final tally = aliceChat.conversations['bob']!.single.content! as PollContent;
      expect(tally.votes, {
        'bob': [1],
      });
      expect(tally.votesFor(1), 1);

      final stuffed = RealtimeEvent(
        type: 'message',
        senderId: 'alice',
        senderDeviceId: alice.identity.deviceId,
        payload: await MessageCipher(userId: 'alice', identity: alice.identity).encrypt(
          'bob',
          (await KeyDirectory(directory.client(), ownerId: 'alice').keysFor('bob')).devices.single,
          {
            'id': 'stuffed',
            'text': '',
            'sent_at': 1,
            'content': {
              'type': 'poll',
              'question': 'Rigged?',
              'options': ['A', 'B'],
              'multiple': false,
              'votes': {
                'carol': [0],
              },
            },
          },
        ),
      );
      bobTransport.events$.add(stuffed);
      await settle();
      final rigged = bobChat.conversations['alice']!.firstWhere((message) => message.id == 'stuffed').content! as PollContent;
      expect(rigged.votes, isEmpty);
    });

    test('shared contacts and locations are validated', () {
      expect(ContactContent.fromJson({'type': 'contact', 'user_id': 'u1', 'handle': 'bob#1', 'name': ''})!.name, 'bob#1');
      expect(MessageContent.fromJson({'type': 'contact', 'user_id': '', 'handle': 'x', 'name': 'x'}), isNull);
      final place = LocationContent.fromJson({'type': 'location', 'latitude': -23.55, 'longitude': -46.63, 'label': 'Sé'})!;
      expect(place.coordinates, '-23.55000, -46.63000');
      expect(place.mapLink.host, 'www.openstreetmap.org');
      expect(MessageContent.fromJson({'type': 'location', 'latitude': 95, 'longitude': 0, 'label': ''}), isNull);
      expect(MessageContent.fromJson({'type': 'location', 'latitude': double.nan, 'longitude': 0, 'label': ''}), isNull);
      expect(
        MessageContent.fromJson({
          'type': 'poll',
          'question': 'Q',
          'options': ['only one'],
          'multiple': false,
        }),
        isNull,
      );
    });

    test('unread counts survive a restart', () async {
      final (chat, transport, history) = await service(alice);
      transport.events$.add(
        const RealtimeEvent(
          type: 'pending_hints',
          payload: [
            {'kind': 'message', 'sender_id': 'bob', 'count': 2},
          ],
        ),
      );
      await settle();
      await chat.dispose();
      expect((await history.load()).unread, {'bob': 2});
    });
  });

  group('ChatMessage', () {
    test('serializes and rejects malformed json', () {
      const message = ChatMessage(id: 'a', text: 'b', sentAt: 1, senderId: 'c', status: DeliveryStatus.failed);
      expect(ChatMessage.fromJson(message.toJson())!.status, DeliveryStatus.failed);
      expect(ChatMessage.fromJson({'id': '', 'text': 'x'}), isNull);
    });
  });
}
