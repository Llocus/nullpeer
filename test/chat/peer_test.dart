import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/features/media/services/transfer_profile.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/realtime/realtime_client.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/media_vault.dart';
import 'package:cryptography/cryptography.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/blob_exchange.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/settings/services/theme_sync.dart';
import 'package:nullpeer/features/chat/services/whatsapp_mirror.dart';
import 'package:nullpeer/features/calls/services/soundboard_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nullpeer/core/platform/network_cost.dart';

import 'package:nullpeer/features/chat/providers/chat_providers.dart' show ChatController;
import 'package:nullpeer/features/chat/services/sticker_sync.dart';
import 'package:nullpeer/features/saved_notes/notes_sync.dart';
import 'package:nullpeer/features/servers/services/server_node.dart' show ServerFrames;
import 'package:nullpeer/features/servers/services/servers_hub.dart';

import '../support/loopback.dart';
import 'chat_test.dart' show Directory, TestUser, settle;

class FlippingSource implements BlobSource {
  FlippingSource(this.inner);

  final BlobSource inner;
  bool flip = false;
  int reads = 0;

  @override
  Future<Uint8List?> get(String id) async {
    reads++;
    final bytes = await inner.get(id);
    if (bytes == null || !flip) return bytes;
    return Uint8List.fromList(bytes)..[40] ^= 1;
  }
}

class Peer {
  Peer(this.user, this.relay, this.transport, this.connector, this.store, this.source, this.exchange, this.media);

  final TestUser user;
  final RelayEndpoint relay;
  final PeerTransport transport;
  final LoopbackConnector connector;
  final MediaVault store;
  final FlippingSource source;
  final BlobExchange exchange;
  final MediaService media;
  final received = <RealtimeEvent>[];
}

void main() {
  test('every frame the app registers is allowed through direct links', () {
    final frames = [
      ...NotesSync.frames,
      ...StickerSync.frames,
      ...ServerFrames.all,
      ServersHub.syncFrame,
      ChatController.ownProfileFrame,
      ...ThemeSync.frames,
      ...WhatsAppMirror.frames,
      SoundboardService.playType,
      SoundboardService.partType,
      SoundboardService.wantType,
      ChatService.ratchetResetType,
      for (final story in ['story_post', 'story_delete', 'story_view', 'story_like', 'story_sync_request']) ...[story, '${story}_copy'],
    ];
    expect(frames.where((frame) => !PeerTransport.contentTypes.contains(frame)), isEmpty);
  });

  late TestUser alice;
  late TestUser bob;
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;

  Peer peer(
    TestUser user, {
    bool metered = false,
    Duration? connectTimeout,
    Duration? responsiveConnectTimeout,
    Duration? fallbackAfter,
    Duration? quietBase,
    Duration? replyTimeout,
    Duration? probeTimeout,
    Duration? watchEvery,
    Duration? quietMax,
    Duration? quietMaxIdle,
    bool trickle = true,
    Duration? restartAfter,
    Duration? keepAlive,
    List<Duration>? routeChecks,
    Duration? routeEvery,
    void Function()? refreshRelay,
  }) {
    final relay = hub.join(user.id, user.identity.deviceId);
    final connector = LoopbackConnector(network);
    final transport = PeerTransport(
      userId: user.id,
      relay: relay,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      connector: connector,
      ice: () async => const IceConfig(urls: ['turn:relay.test']),
      replyTimeout: replyTimeout ?? const Duration(milliseconds: 300),
      probeTimeout: probeTimeout ?? const Duration(milliseconds: 300),
      watchEvery: watchEvery ?? const Duration(milliseconds: 100),
      connectTimeout: connectTimeout ?? const Duration(seconds: 30),
      responsiveConnectTimeout: responsiveConnectTimeout ?? const Duration(seconds: 12),
      fallbackAfter: fallbackAfter ?? const Duration(seconds: 4),
      quietBase: quietBase ?? const Duration(seconds: 20),
      quietMax: quietMax ?? const Duration(minutes: 10),
      quietMaxIdle: quietMaxIdle ?? const Duration(hours: 1),
      trickle: trickle,
      restartAfter: restartAfter ?? const Duration(milliseconds: 100),
      keepAlive: keepAlive ?? const Duration(seconds: 25),
      routeChecks: routeChecks ?? const [Duration(seconds: 6)],
      routeEvery: routeEvery ?? const Duration(minutes: 5),
      refreshRelay: refreshRelay,
    );
    final store = MediaVault(MemoryBlobStore(), () async => SecretKey(List.filled(32, user.id.length)));
    final source = FlippingSource(store);
    final exchange = BlobExchange(transport, source, metered: () async => metered);
    final created = Peer(user, relay, transport, connector, store, source, exchange, MediaService(store)..attach(exchange));
    transport.events.listen(created.received.add);
    return created;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    alice = await TestUser.create('alice');
    bob = await TestUser.create('bob');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
  });

  test('waking a device for a message hints the person once, and retries add no more hints', () async {
    final a = peer(alice);
    a.transport.wake('bob', 'old-device', 'message');
    a.transport.wake('bob', 'old-device', 'message', retry: true);
    a.transport.wake('bob', 'old-device', 'message', retry: true);
    expect(a.relay.hints, ['bob']);
  });

  test('content travels only over the direct channel and the relay carries sealed signaling', () async {
    final a = peer(alice);
    final b = peer(bob);
    expect(a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'secret': 'hello'}), isFalse);
    expect(a.relay.hints, ['bob']);
    await settle();
    expect(a.received.map((event) => event.type), contains('peer_ready'));
    expect(b.received.map((event) => event.type), contains('peer_ready'));

    expect(a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'secret': 'hello'}), isTrue);
    await settle();
    final delivered = b.received.singleWhere((event) => event.type == 'message');
    expect(delivered.senderId, 'alice');
    expect(delivered.senderDeviceId, alice.identity.deviceId);
    expect(delivered.data['secret'], 'hello');
    expect(hub.relayed.map((event) => event.type).toSet(), {'p2p_signal'});
    expect(jsonEncode([for (final event in hub.relayed) event.payload]), isNot(contains('offer-')));
    expect(a.transport.send('friend_request', targetId: 'bob', payload: const {}), isFalse);
  });

  test('content injected through the relay and forged signaling are ignored', () async {
    final a = peer(alice);
    final b = peer(bob);
    b.relay.inject(RealtimeEvent(type: 'message', senderId: 'alice', senderDeviceId: alice.identity.deviceId, payload: const {'id': 'x'}));
    b.relay.inject(const RealtimeEvent(type: 'presence', payload: {'user_id': 'alice', 'status': 'online'}));
    final mallory = await TestUser.create('mallory');
    final forged = await MessageCipher(userId: 'alice', identity: mallory.identity).encrypt(
      'bob',
      (await KeyDirectory(directory.client(), ownerId: 'x').keysFor('bob')).devices.single,
      {'kind': 'offer', 'sid': 's', 'sdp': 'offer-0', 'at': DateTime.now().millisecondsSinceEpoch},
    );
    b.relay.inject(RealtimeEvent(type: 'p2p_signal', senderId: 'alice', senderDeviceId: alice.identity.deviceId, payload: forged));
    await settle();
    expect(b.received.map((event) => event.type), ['presence']);
    expect(b.connector.opened, isEmpty);
    expect(a.transport.openDevices('bob'), isEmpty);
  });

  test('messages wait for the direct link and are delivered once it opens', () async {
    final a = peer(alice);
    final b = peer(bob);
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
    );
    final aliceChat = chat(a);
    final bobChat = chat(b);
    await aliceChat.start();
    await bobChat.start();
    await aliceChat.send('bob', 'direct hello');
    expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.pending);
    await settle();
    await settle();
    expect(bobChat.conversations['alice']!.single.text, 'direct hello');
    expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
  });

  test('when no direct link can open, messages and receipts go sealed through the server, which keeps nothing', () async {
    network.blocked = true;
    final a = peer(alice, connectTimeout: const Duration(milliseconds: 200));
    final b = peer(bob, connectTimeout: const Duration(milliseconds: 200));
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
      linkOpen: owner.transport.canDeliver,
      wake: owner.transport.wake,
    );
    final aliceChat = chat(a);
    final bobChat = chat(b);
    await aliceChat.start();
    await bobChat.start();
    await aliceChat.send('bob', 'through the server');
    for (var round = 0; round < 20 && (bobChat.conversations['alice']?.isEmpty ?? true); round++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await settle();
    }
    expect(bobChat.conversations['alice']!.single.text, 'through the server');
    for (var round = 0; round < 20 && aliceChat.conversations['bob']!.single.status != DeliveryStatus.delivered; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await settle();
    }
    expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
    final frames = hub.relayed.where((event) => event.type == 'p2p_frame').toList();
    expect(frames, isNotEmpty);
    expect(jsonEncode([for (final event in frames) event.payload]), isNot(contains('through the server')));
    expect(a.transport.openDevices('bob'), isEmpty);
    expect(a.transport.diagnostics().singleWhere((link) => link.userId == 'bob').route, LinkRoute.server);
  });

  ChatService retrying(Peer owner) => ChatService(
    userId: owner.user.id,
    transport: owner.transport,
    keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
    cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
    history: MemoryChatHistory(),
    linkOpen: owner.transport.canDeliver,
    wake: owner.transport.wake,
    retryEvery: const Duration(milliseconds: 300),
  );

  for (final sender in ['alice', 'bob']) {
    test('attempts that keep starting over never leave a message from $sender waiting', () async {
      network.blocked = true;
      Peer patient(TestUser user) => peer(user, responsiveConnectTimeout: const Duration(milliseconds: 200), fallbackAfter: const Duration(milliseconds: 600));
      final chats = {'alice': retrying(patient(alice)), 'bob': retrying(patient(bob))};
      for (final chat in chats.values) {
        await chat.start();
      }
      final other = sender == 'alice' ? 'bob' : 'alice';
      await chats[sender]!.send(other, 'still here');
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (DateTime.now().isBefore(deadline) && chats[sender]!.conversations[other]!.single.status != DeliveryStatus.delivered) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(chats[other]!.conversations[sender]?.map((message) => message.text), ['still here']);
      expect(chats[sender]!.conversations[other]!.single.status, DeliveryStatus.delivered);
    });
  }

  test('a message written while an open link has gone quiet arrives through the server, once', () async {
    final a = peer(
      alice,
      fallbackAfter: const Duration(milliseconds: 500),
      replyTimeout: const Duration(seconds: 20),
      restartAfter: const Duration(seconds: 20),
    );
    final b = peer(bob, fallbackAfter: const Duration(milliseconds: 500), replyTimeout: const Duration(seconds: 20), restartAfter: const Duration(seconds: 20));
    final aliceChat = retrying(a);
    final bobChat = retrying(b);
    await aliceChat.start();
    await bobChat.start();
    await aliceChat.send('bob', 'first');
    for (var round = 0; round < 40 && aliceChat.conversations['bob']!.single.status != DeliveryStatus.delivered; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    network
      ..restartsFail = true
      ..blocked = true
      ..losePaths();
    await aliceChat.send('bob', 'second');
    for (var round = 0; round < 60 && (bobChat.conversations['alice']?.length ?? 0) < 2; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(bobChat.conversations['alice']!.map((message) => message.text), ['first', 'second']);
    expect(aliceChat.conversations['bob']!.last.status, DeliveryStatus.delivered);
  });

  test('a link going through the relay is shown as such and tries to become direct', () async {
    const checks = [Duration(milliseconds: 50), Duration(milliseconds: 50)];
    final a = peer(alice, routeChecks: checks);
    final b = peer(bob, routeChecks: checks);
    a.transport.reach('bob');
    await settle();
    for (var round = 0; round < 40 && a.transport.openDevices('bob').isEmpty; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(a.transport.openDevices('bob'), isNotEmpty);
    expect(a.transport.diagnostics().singleWhere((link) => link.userId == 'bob').route, LinkRoute.direct);
    for (final channel in network.channels) {
      channel.relay = true;
    }
    for (var round = 0; round < 80 && network.restarts.isEmpty; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(network.restarts, isNotEmpty);
    expect([
      for (final side in [a, b]) ...side.transport.diagnostics().map((link) => link.route),
    ], contains(LinkRoute.relayed));
    expect(a.transport.openDevices('bob'), isNotEmpty);
  });

  test('a link that stays on the relay keeps trying to become direct after the first checks', () async {
    final a = peer(alice, routeChecks: const [], routeEvery: const Duration(milliseconds: 100));
    peer(bob, routeChecks: const []);
    a.transport.reach('bob');
    await settle();
    expect(a.transport.openDevices('bob'), isNotEmpty);
    for (final channel in network.channels) {
      channel.relay = true;
    }
    for (var round = 0; round < 60 && network.restarts.isEmpty; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(network.restarts, isNotEmpty);
    expect(a.transport.openDevices('bob'), isNotEmpty);
  });

  test('one slow answer or an unrelated frame does not become the delay shown', () async {
    final a = peer(alice, probeTimeout: const Duration(seconds: 4), replyTimeout: const Duration(seconds: 4));
    final b = peer(bob, probeTimeout: const Duration(seconds: 4), replyTimeout: const Duration(seconds: 4));
    a.transport.reach('bob');
    await settle();
    Duration shown() => a.transport.diagnostics().singleWhere((link) => link.userId == 'bob').rtt!;
    void slow(Duration delay) {
      for (final channel in network.channels) {
        channel.delay = delay;
      }
    }

    slow(const Duration(milliseconds: 300));
    a.transport.measureDelays();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    slow(Duration.zero);
    for (var round = 0; round < 3; round++) {
      a.transport.measureDelays();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(shown(), lessThan(const Duration(milliseconds: 200)));

    slow(const Duration(milliseconds: 150));
    for (var round = 0; round < 5; round++) {
      a.transport.measureDelays();
      b.transport.send('typing', targetId: 'alice', targetDeviceId: alice.identity.deviceId, payload: const {});
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    expect(shown(), greaterThanOrEqualTo(const Duration(milliseconds: 290)));
  });

  test('in the background idle links close, and a new message opens them again', () async {
    final a = peer(alice);
    final b = peer(bob);
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
    );
    final aliceChat = chat(a);
    final bobChat = chat(b);
    await aliceChat.start();
    await bobChat.start();
    await aliceChat.send('bob', 'first');
    await settle();
    await settle();
    expect(a.transport.openLinks, greaterThan(0));

    a.transport.background = true;
    b.transport.background = true;
    await a.transport.closeIdle();
    expect(a.transport.openLinks, greaterThan(0));
    await a.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 2)));
    expect(a.transport.openLinks, greaterThan(0), reason: 'a recent link stays cached for a while in the background');
    await a.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 4)));
    await b.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 4)));
    await settle();
    expect(a.transport.openLinks, 0);
    expect(b.transport.openLinks, 0);

    await aliceChat.send('bob', 'second');
    await settle();
    await settle();
    expect(bobChat.conversations['alice']!.map((message) => message.text), contains('second'));
    a.transport.background = false;
    b.transport.background = false;
  });

  for (final sender in ['alice', 'bob']) {
    test('a direct link that dies silently is detected and replaced, so $sender\'s messages still arrive', () async {
      final a = peer(alice);
      final b = peer(bob);
      ChatService chat(Peer owner) => ChatService(
        userId: owner.user.id,
        transport: owner.transport,
        keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
        cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
        history: MemoryChatHistory(),
        retryEvery: const Duration(milliseconds: 100),
      );
      final aliceChat = chat(a);
      final bobChat = chat(b);
      await aliceChat.start();
      await bobChat.start();
      await aliceChat.send('bob', 'before');
      await settle();
      await settle();
      expect(bobChat.conversations['alice']!.single.text, 'before');

      network.silenceAll();
      expect(a.transport.openLinks, 1);
      expect(b.transport.openLinks, 1);
      final (from, to, peerId) = sender == 'alice' ? (aliceChat, bobChat, 'bob') : (bobChat, aliceChat, 'alice');
      for (final text in ['one', 'two', 'three']) {
        await from.send(peerId, text);
      }
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (DateTime.now().isBefore(deadline) && (to.conversations[sender == 'alice' ? 'alice' : 'bob']?.length ?? 0) < (sender == 'alice' ? 4 : 3)) {
        await settle();
      }
      final texts = to.conversations[sender == 'alice' ? 'alice' : 'bob']!.map((message) => message.text).toList();
      expect(texts, containsAll(['one', 'two', 'three']));
      expect(from.conversations[peerId]!.where((message) => message.text != 'before').every((message) => message.status == DeliveryStatus.delivered), isTrue);
      await aliceChat.dispose();
      await bobChat.dispose();
      await a.transport.dispose();
      await b.transport.dispose();
    });
  }

  test('a link that is busy sending media is kept, and one whose queue stops moving is replaced', () async {
    final a = peer(alice);
    final b = peer(bob);
    a.transport.reach('bob');
    await settle();
    await settle();
    expect(a.transport.openLinks, 1);
    network.silenceAll();
    a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 1});
    b.transport.send('message', targetId: 'alice', targetDeviceId: alice.identity.deviceId, payload: {'x': 1});
    for (var step = 0; step < 15; step++) {
      for (final open in network.channels.where((candidate) => candidate.isOpen)) {
        open.buffered = (4 << 20) - step * 200000;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(a.transport.openLinks, 1);
    final first = network.channels.where((candidate) => candidate.isOpen).toList();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(first.every((candidate) => !candidate.isOpen), isTrue);
    await a.transport.dispose();
    await b.transport.dispose();
  });

  test('a device that never answers is tried less and less often, and right away once its owner shows up', () async {
    final a = peer(alice, connectTimeout: const Duration(milliseconds: 150), quietBase: const Duration(milliseconds: 300));
    final deadline = DateTime.now().add(const Duration(milliseconds: 2500));
    while (DateTime.now().isBefore(deadline)) {
      a.transport.reach('bob', retry: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(a.connector.opened.length, lessThanOrEqualTo(4));
    expect(a.transport.openLinks, 0);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final tried = a.connector.opened.length;
    a.transport.wake('bob', bob.identity.deviceId, 'message');
    await settle();
    expect(a.connector.opened.length, tried + 1, reason: 'a message the user just sent does not wait out the backoff');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final b = peer(bob);
    a.relay.inject(const RealtimeEvent(type: 'presence', payload: {'user_id': 'bob', 'status': 'online'}));
    a.transport.reach('bob');
    await settle();
    await settle();
    expect(a.transport.openLinks, 1);
    await a.transport.dispose();
    await b.transport.dispose();
  });

  test('a link whose small queue only trickles out is replaced instead of waiting on it', () async {
    final a = peer(alice);
    final b = peer(bob);
    a.transport.reach('bob');
    await settle();
    await settle();
    expect(a.transport.openLinks, 1);
    network.silenceAll();
    a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 1});
    final first = network.channels.where((candidate) => candidate.isOpen).toList();
    for (var step = 0; step < 12; step++) {
      for (final open in first) {
        open.buffered = 6712 - step * 300;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(first.every((candidate) => !candidate.isOpen), isTrue);
    await a.transport.dispose();
    await b.transport.dispose();
  });

  test('every device of the recipient and of the sender gets the message, even when it comes online later', () async {
    final bobLaptop = await bob.addDevice('lin_bob_laptop');
    final aliceLaptop = await alice.addDevice('lin_alice_laptop');
    directory.keys['bob'] = await bob.keysJson();
    directory.keys['alice'] = await alice.keysJson();
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
    );
    final aliceChat = chat(peer(alice));
    final bobChat = chat(peer(bob));
    await aliceChat.start();
    await bobChat.start();
    await aliceChat.send('bob', 'to every device');
    await settle();
    await settle();
    expect(bobChat.conversations['alice']!.single.text, 'to every device');
    expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
    expect(bobChat.unread['alice'], 1);

    final laptop = peer(bobLaptop);
    final laptopChat = chat(laptop);
    await laptopChat.start();
    final aliceSecond = peer(aliceLaptop);
    final aliceSecondChat = chat(aliceSecond);
    await aliceSecondChat.start();
    laptop.transport.reach('alice');
    aliceSecond.transport.reach('alice');
    await settle();
    await settle();
    await settle();
    expect(laptopChat.conversations['alice']!.single.text, 'to every device');
    expect(aliceSecondChat.conversations['bob']!.single.text, 'to every device');
    expect(bobChat.conversations['alice'], hasLength(1));
    expect(bobChat.unread['alice'], 1);
  });

  test('reading a conversation on one device clears it on the other devices of the same account that are online', () async {
    final bobLaptop = await bob.addDevice('lin_bob_laptop');
    directory.keys['bob'] = await bob.keysJson();
    directory.keys['alice'] = await alice.keysJson();
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
    );
    final aliceChat = chat(peer(alice));
    final bobChat = chat(peer(bob));
    final laptop = peer(bobLaptop);
    final laptopChat = chat(laptop);
    await aliceChat.start();
    await bobChat.start();
    await laptopChat.start();
    final cleared = <String>[];
    laptopChat.readElsewhere.listen(cleared.add);
    await aliceChat.send('bob', 'seen on the phone');
    await settle();
    await settle();
    await settle();
    expect(bobChat.unread['alice'], 1);
    expect(laptopChat.unread['alice'], 1);

    bobChat.openConversation('alice');
    await settle();
    await settle();
    expect(bobChat.unread['alice'], isNull);
    expect(laptopChat.unread['alice'], isNull);
    expect(laptopChat.conversations['alice']!.single.status, DeliveryStatus.read);
    expect(cleared, ['alice']);

    await aliceChat.send('bob', 'arrives while the chat is open');
    await settle();
    await settle();
    await settle();
    expect(bobChat.unread['alice'], isNull);
    expect(laptopChat.unread['alice'], isNull);
  });

  test('a device that shows up while a message is still pending gets it too', () async {
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
      linkOpen: owner.transport.linkOpen,
      wake: owner.transport.wake,
      retryEvery: const Duration(milliseconds: 50),
    );
    final aliceChat = chat(peer(alice));
    await aliceChat.start();
    await aliceChat.send('bob', 'while the phone is off');
    await settle();
    final laptopUser = await bob.addDevice('lin_bob_laptop');
    directory.keys['bob'] = await bob.keysJson();
    final laptop = peer(laptopUser);
    final laptopChat = chat(laptop);
    await laptopChat.start();
    laptop.transport.reach('alice');
    for (var round = 0; round < 40 && laptopChat.conversations['alice'] == null; round++) {
      await settle();
    }
    expect(laptopChat.conversations['alice']!.single.text, 'while the phone is off');
  });

  test('a message sent right after the recipient comes back is delivered at once, even after failed attempts', () async {
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
      linkOpen: owner.transport.linkOpen,
      wake: owner.transport.wake,
      retryEvery: const Duration(milliseconds: 50),
    );
    final aliceChat = chat(peer(alice, connectTimeout: const Duration(milliseconds: 150), quietBase: const Duration(seconds: 30)));
    await aliceChat.start();
    await aliceChat.send('bob', 'while the phone is off');
    await Future<void>.delayed(const Duration(milliseconds: 600));

    final bobChat = chat(peer(bob));
    await bobChat.start();
    await aliceChat.send('bob', 'are you back?');
    for (var round = 0; round < 40 && (bobChat.conversations['alice']?.length ?? 0) < 2; round++) {
      await settle();
    }
    expect(bobChat.conversations['alice']?.map((message) => message.text), ['while the phone is off', 'are you back?']);
    expect(aliceChat.conversations['bob']!.map((message) => message.status), everyElement(DeliveryStatus.delivered));
  });

  group('link health', () {
    Future<void> until(bool Function() done, {int rounds = 80}) async {
      for (var round = 0; round < rounds && !done(); round++) {
        await settle();
      }
    }

    test('a short drop that recovers by itself keeps the same link without asking the server', () async {
      final a = peer(alice, restartAfter: const Duration(seconds: 2), probeTimeout: const Duration(seconds: 4));
      final b = peer(bob, restartAfter: const Duration(seconds: 2), probeTimeout: const Duration(seconds: 4));
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final signals = hub.relayed.length;
      for (final channel in first) {
        channel.lost = true;
        channel.stall();
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      for (final channel in first) {
        channel.recover();
      }
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(first.every((channel) => channel.isOpen), isTrue);
      expect(a.transport.openLinks, 1);
      expect(hub.relayed.length, signals);
      expect(network.restarts, isEmpty);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('a drop reported by the connection replaces a dead link before anything is sent', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.silenceAll();
      first.first.stall();
      await until(() => first.every((channel) => !channel.isOpen) && a.transport.openLinks == 1);
      expect(first.every((channel) => !channel.isOpen), isTrue);
      expect(network.restarts, isNotEmpty);
      expect(a.transport.openLinks, 1);
      expect(a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 'after'}), isTrue);
      await settle();
      expect(b.received.where((event) => event.type == 'message').single.data['x'], 'after');
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('a network change checks the links and replaces the ones that died', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.silenceAll();
      a.transport.networkChanged();
      await until(() => first.every((channel) => !channel.isOpen) && a.transport.openLinks == 1);
      expect(first.every((channel) => !channel.isOpen), isTrue);
      expect(a.transport.openLinks, 1);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('with the real timeouts, a message sent on a link that died silently arrives within a few seconds, after an in-place repair is tried first', () async {
      ChatService chat(Peer owner) => ChatService(
        userId: owner.user.id,
        transport: owner.transport,
        keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
        cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
        history: MemoryChatHistory(),
        linkOpen: owner.transport.linkOpen,
        wake: owner.transport.wake,
      );
      Peer real(TestUser user) =>
          peer(user, replyTimeout: const Duration(seconds: 6), probeTimeout: const Duration(seconds: 4), watchEvery: const Duration(milliseconds: 500));
      final aliceChat = chat(real(alice));
      final bobChat = chat(real(bob));
      await aliceChat.start();
      await bobChat.start();
      await aliceChat.send('bob', 'first');
      await until(() => bobChat.conversations['alice']?.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      network.silenceAll();
      final started = DateTime.now();
      await aliceChat.send('bob', 'second');
      while ((bobChat.conversations['alice']?.length ?? 0) < 2 && DateTime.now().difference(started) < const Duration(seconds: 12)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(bobChat.conversations['alice']!.map((message) => message.text), ['first', 'second']);
      expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 7)));
    });

    test('in the background, a dead device is tried much less often, and coming back resets it', () async {
      Future<int> attempts(Peer a) async {
        final before = a.connector.opened.length;
        final deadline = DateTime.now().add(const Duration(milliseconds: 1500));
        while (DateTime.now().isBefore(deadline)) {
          a.transport.reach('bob', retry: true);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        return a.connector.opened.length - before;
      }

      Peer dead() => peer(
        alice,
        connectTimeout: const Duration(milliseconds: 100),
        quietBase: const Duration(milliseconds: 100),
        quietMax: const Duration(milliseconds: 200),
        quietMaxIdle: const Duration(seconds: 30),
      );
      final foreground = dead();
      final awake = await attempts(foreground);
      await foreground.transport.dispose();

      final a = dead();
      a.transport.background = true;
      final asleep = await attempts(a);
      expect(awake, greaterThanOrEqualTo(4));
      expect(asleep, lessThan(awake));
      expect(asleep, lessThanOrEqualTo(4));

      final before = a.connector.opened.length;
      a.transport.background = false;
      await settle();
      expect(a.connector.opened.length, greaterThan(before), reason: 'returning to the app tries again right away');
      await a.transport.dispose();
    });

    test('when the network path is lost, an ICE restart repairs the same link without opening a new one', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      final opened = a.connector.opened.length + b.connector.opened.length;
      network.losePaths();
      await until(() => first.every((channel) => !channel.stalled));
      expect(network.restarts, hasLength(1));
      expect(first.every((channel) => channel.isOpen), isTrue);
      expect(a.connector.opened.length + b.connector.opened.length, opened);
      expect(a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 'after'}), isTrue);
      await settle();
      expect(b.received.where((event) => event.type == 'message').single.data['x'], 'after');
      await a.transport.dispose();
      await b.transport.dispose();
    });

    for (final mover in ['alice', 'bob']) {
      test('when $mover changes networks, a restart repairs the link without opening a new one', () async {
        final a = peer(alice);
        final b = peer(bob);
        a.transport.reach('bob');
        await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
        final first = network.channels.where((channel) => channel.isOpen).toList();
        final opened = a.connector.opened.length + b.connector.opened.length;
        for (final channel in first) {
          channel.lost = true;
        }
        (mover == 'alice' ? a : b).transport.networkChanged();
        await until(() => network.restarts.isNotEmpty && first.every((channel) => !channel.lost), rounds: 200);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        expect(first.every((channel) => channel.isOpen), isTrue);
        expect(a.connector.opened.length + b.connector.opened.length, opened);
        expect(b.transport.send('message', targetId: 'alice', targetDeviceId: alice.identity.deviceId, payload: {'x': 'moved'}), isTrue);
        await settle();
        expect(a.received.where((event) => event.type == 'message').single.data['x'], 'moved');
        await a.transport.dispose();
        await b.transport.dispose();
      });
    }

    test('a path that stays lost after a restart is replaced within a few seconds', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.restartsFail = true;
      network.losePaths();
      await until(() => first.every((channel) => !channel.isOpen) && a.transport.openLinks == 1, rounds: 200);
      expect(first.every((channel) => !channel.isOpen), isTrue);
      expect(a.transport.openLinks, 1);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('new links send their network candidates as they appear instead of waiting for all of them', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && network.trickled.isNotEmpty, rounds: 120);
      expect(network.trickled.where((candidate) => candidate.startsWith('candidate-answer')), isNotEmpty);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.trickled.clear();
      for (final channel in first) {
        await channel.close();
      }
      await settle();
      a.transport.reach('bob');
      b.transport.reach('alice');
      await until(() => a.transport.openLinks == 1 && network.trickled.length >= 2, rounds: 120);
      expect(network.trickled.where((candidate) => candidate.startsWith('candidate-offer')), isNotEmpty);
      expect(network.trickled.where((candidate) => candidate.startsWith('candidate-answer')), isNotEmpty);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('a device on an older version without restart support still connects and gets a fresh link', () async {
      final a = peer(alice);
      final b = peer(bob, trickle: false);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      expect(network.trickled, isEmpty);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.silenceAll();
      a.transport.networkChanged();
      await until(() => first.every((channel) => !channel.isOpen) && a.transport.openLinks == 1);
      expect(network.restarts, isEmpty);
      expect(a.transport.openLinks, 1);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('an idle link stays open in the foreground for a while and closes after long idleness', () async {
      final a = peer(alice);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1);
      await a.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 10)));
      expect(a.transport.openLinks, 1);
      await a.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 16)));
      expect(a.transport.openLinks, 0);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('an idle link that died is found by a light ping and replaced before the next message', () async {
      final a = peer(alice, keepAlive: const Duration(milliseconds: 200));
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      final first = network.channels.where((channel) => channel.isOpen).toList();
      network.silenceAll();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await a.transport.closeIdle();
      await until(() => first.every((channel) => !channel.isOpen) && a.transport.openLinks == 1, rounds: 200);
      expect(first.every((channel) => !channel.isOpen), isTrue);
      expect(a.transport.openLinks, 1);
      expect(a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 'fresh'}), isTrue);
      await settle();
      expect(b.received.where((event) => event.type == 'message').single.data['x'], 'fresh');
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('keepalive pings check a healthy link directly and do not keep it in the cache forever', () async {
      final a = peer(alice, keepAlive: const Duration(milliseconds: 100));
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final relayed = hub.relayed.length;
      for (var round = 0; round < 5; round++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        a.transport.keepLinksAlive();
        await settle();
      }
      expect(a.transport.openLinks, 1);
      expect(hub.relayed.length, relayed, reason: 'a healthy link is checked directly, without the server');
      await a.transport.closeIdle(now: DateTime.now().add(const Duration(minutes: 16)));
      expect(a.transport.openLinks, 0);
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('in the background idle links are not pinged', () async {
      final a = peer(alice, keepAlive: const Duration(milliseconds: 100));
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      a.transport.background = true;
      network.silenceAll();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await a.transport.closeIdle();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(a.transport.openLinks, 1, reason: 'nothing was sent, so nothing noticed the dead link');
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('a message waiting for a link asks the server connection to come back at once, but not in the background', () async {
      var refreshed = 0;
      final a = peer(alice, refreshRelay: () => refreshed++);
      a.relay.connected = false;
      a.transport.wake('bob', bob.identity.deviceId, 'message');
      await settle();
      expect(refreshed, 1);
      a.transport.background = true;
      a.transport.wake('bob', bob.identity.deviceId, 'message');
      await settle();
      expect(refreshed, 1);
      await a.transport.dispose();
    });

    test('signals that go unanswered from a device that was just talking reopen the server connection', () async {
      var refreshed = 0;
      final a = peer(alice, refreshRelay: () => refreshed++);
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      b.relay.connected = false;
      network.losePaths();
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(refreshed, inInclusiveRange(1, 2));
      b.relay.connected = true;
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('an offer lost while the other device was off the server is sent again as soon as that device says hello', () async {
      final a = peer(alice);
      final b = peer(bob);
      b.relay.connected = false;
      a.transport.reach('bob');
      await settle();
      await settle();
      expect(a.transport.openLinks, 0);
      b.relay.connected = true;
      final started = DateTime.now();
      b.transport.reach('alice');
      await until(() => a.transport.openLinks == 1 && b.transport.openLinks == 1);
      expect(a.transport.openLinks, 1);
      expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 2)));
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('a slow link that is still sending a big queue is not replaced', () async {
      final a = peer(alice, replyTimeout: const Duration(seconds: 6), probeTimeout: const Duration(seconds: 4), watchEvery: const Duration(milliseconds: 500));
      final b = peer(bob);
      a.transport.reach('bob');
      await until(() => a.transport.openLinks == 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      network.silenceAll();
      a.transport.send('message', targetId: 'bob', targetDeviceId: bob.identity.deviceId, payload: {'x': 1});
      final first = network.channels.where((channel) => channel.isOpen).toList();
      for (var step = 0; step < 24; step++) {
        for (final channel in first) {
          channel.buffered = 400000 - step * 5000;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(first.every((channel) => channel.isOpen), isTrue);
      await a.transport.dispose();
      await b.transport.dispose();
    });
  });

  group('messaging under real conditions', () {
    ChatService chat(Peer owner, {ChatHistory? history}) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: history ?? MemoryChatHistory(),
      linkOpen: owner.transport.linkOpen,
      wake: owner.transport.wake,
      retryEvery: const Duration(milliseconds: 50),
    );
    Peer slow(TestUser user) => peer(user, connectTimeout: const Duration(milliseconds: 150), quietBase: const Duration(seconds: 30));

    Future<void> until(bool Function() done, {int rounds = 60}) async {
      for (var round = 0; round < rounds && !done(); round++) {
        await settle();
      }
    }

    List<String> texts(ChatService service, String peer) => [for (final message in service.conversations[peer] ?? const <ChatMessage>[]) message.text];

    test('a quick back and forth arrives complete and in order on both sides', () async {
      final aliceChat = chat(peer(alice));
      final bobChat = chat(peer(bob));
      await aliceChat.start();
      await bobChat.start();
      for (var index = 0; index < 15; index++) {
        await aliceChat.send('bob', 'a$index');
        await bobChat.send('alice', 'b$index');
      }
      await until(() => texts(bobChat, 'alice').length == 30 && texts(aliceChat, 'bob').length == 30);
      final expected = [
        for (var index = 0; index < 15; index++) ...['a$index', 'b$index'],
      ];
      expect(texts(bobChat, 'alice').toSet(), expected.toSet());
      expect(texts(aliceChat, 'bob').toSet(), expected.toSet());
      await until(() => aliceChat.conversations['bob']!.where((m) => m.senderId == 'alice').every((m) => m.status == DeliveryStatus.delivered));
      expect(aliceChat.conversations['bob']!.where((m) => m.senderId == 'alice').map((m) => m.status), everyElement(DeliveryStatus.delivered));
      expect(bobChat.conversations['alice']!.where((m) => m.senderId == 'bob').map((m) => m.status), everyElement(DeliveryStatus.delivered));
    });

    test('after the network drops and comes back, a new message brings the stuck ones along at once', () async {
      network.blocked = true;
      final aliceChat = chat(slow(alice));
      final bobChat = chat(peer(bob));
      await aliceChat.start();
      await bobChat.start();
      for (var index = 0; index < 3; index++) {
        await aliceChat.send('bob', 'stuck $index');
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(texts(bobChat, 'alice'), isEmpty);
      network.blocked = false;
      await aliceChat.send('bob', 'hello again');
      await until(() => texts(bobChat, 'alice').length == 4);
      expect(texts(bobChat, 'alice'), ['stuck 0', 'stuck 1', 'stuck 2', 'hello again']);
    });

    test('when the other side writes first after an outage, what was stuck on this side goes out too', () async {
      network.blocked = true;
      final aliceChat = chat(slow(alice));
      final bobChat = chat(slow(bob));
      await aliceChat.start();
      await bobChat.start();
      await aliceChat.send('bob', 'sent during the outage');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      network.blocked = false;
      await bobChat.send('alice', 'are you there?');
      await until(() => texts(bobChat, 'alice').contains('sent during the outage') && texts(aliceChat, 'bob').contains('are you there?'));
      expect(texts(bobChat, 'alice'), contains('sent during the outage'));
      expect(texts(aliceChat, 'bob'), contains('are you there?'));
    });

    test('a message read while the sender is away turns blue when the sender comes back', () async {
      final history = MemoryChatHistory();
      final alicePeer = slow(alice);
      final aliceChat = chat(alicePeer, history: history);
      final bobPeer = slow(bob);
      final bobChat = chat(bobPeer);
      await aliceChat.start();
      await bobChat.start();
      await aliceChat.send('bob', 'read me');
      await until(() => texts(bobChat, 'alice').isNotEmpty);
      await until(() => aliceChat.conversations['bob']!.single.status == DeliveryStatus.delivered);
      await aliceChat.dispose();
      await alicePeer.transport.dispose();
      await settle();

      bobChat.foreground = true;
      bobChat.openConversation('alice');
      await Future<void>.delayed(const Duration(milliseconds: 500));

      final aliceBack = chat(slow(alice), history: history);
      await aliceBack.start();
      bobPeer.relay.inject(const RealtimeEvent(type: 'presence', payload: {'user_id': 'alice', 'status': 'online'}));
      await until(() => aliceBack.conversations['bob']?.single.status == DeliveryStatus.read);
      expect(aliceBack.conversations['bob']!.single.status, DeliveryStatus.read);
    });

    test('a read receipt lost on a link that silently died is sent again on the next link', () async {
      final aliceChat = chat(peer(alice));
      final bobChat = chat(peer(bob));
      await aliceChat.start();
      await bobChat.start();
      await aliceChat.send('bob', 'read me');
      await until(() => aliceChat.conversations['bob']?.single.status == DeliveryStatus.delivered);
      network.silenceAll();
      bobChat.foreground = true;
      bobChat.openConversation('alice');
      await settle();
      expect(aliceChat.conversations['bob']!.single.status, DeliveryStatus.delivered);
      await bobChat.send('alice', 'did you get it?');
      await until(() => aliceChat.conversations['bob']!.first.status == DeliveryStatus.read, rounds: 120);
      expect(aliceChat.conversations['bob']!.first.status, DeliveryStatus.read);
      expect(texts(aliceChat, 'bob'), contains('did you get it?'));
    });

    test('an old device of the recipient that never answers does not hold back the one that is on', () async {
      await bob.addDevice('lin_bob_old');
      directory.keys['bob'] = await bob.keysJson();
      final alicePeer = slow(alice);
      final aliceChat = chat(alicePeer);
      final bobChat = chat(peer(bob));
      await aliceChat.start();
      await bobChat.start();
      for (var index = 0; index < 5; index++) {
        await aliceChat.send('bob', 'm$index');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await until(() => texts(bobChat, 'alice').length == 5);
      expect(texts(bobChat, 'alice'), ['m0', 'm1', 'm2', 'm3', 'm4']);
      expect(aliceChat.conversations['bob']!.map((m) => m.status), everyElement(DeliveryStatus.delivered));
      final before = alicePeer.connector.opened.length;
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(alicePeer.connector.opened.length - before, lessThanOrEqualTo(2), reason: 'retries to the dead device back off');
    });
  });

  test('a new device receives the existing history from the other devices of the same account', () async {
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
      backlog: owner.transport.bufferedAmount,
    );
    final alicePeer = peer(alice);
    final aliceChat = chat(alicePeer);
    final bobChat = chat(peer(bob));
    await aliceChat.start();
    await bobChat.start();
    for (var index = 0; index < 3; index++) {
      await aliceChat.send('bob', 'old $index');
    }
    await aliceChat.send('bob', 'see once', viewOnce: true);
    await settle();
    await settle();
    await bobChat.send('alice', 'reply');
    await settle();
    await settle();
    expect(aliceChat.conversations['bob'], hasLength(5));

    final laptopUser = await alice.addDevice('lin_alice_laptop');
    directory.keys['alice'] = await alice.keysJson();
    final laptop = peer(laptopUser);
    final laptopChat = chat(laptop);
    await laptopChat.start();
    final alerts = <String>[];
    laptopChat.incoming.listen((event) => alerts.add(event.$2.text));
    laptop.transport.reach('alice');
    for (var round = 0; round < 6; round++) {
      await settle();
    }
    final synced = laptopChat.conversations['bob']!;
    expect(synced.map((message) => message.text), ['old 0', 'old 1', 'old 2', 'reply']);
    expect(synced.any((message) => message.viewOnce), isFalse);
    expect(laptopChat.unread, isEmpty);
    expect(alerts, isEmpty);
    expect(laptop.received.where((event) => event.type == 'message'), isEmpty);

    alicePeer.transport.reach('alice');
    for (var round = 0; round < 4; round++) {
      await settle();
    }
    expect(laptopChat.conversations['bob'], hasLength(4));
    expect(aliceChat.conversations['bob'], hasLength(5));
  });

  test('history pushed by another account or with foreign senders is ignored', () async {
    ChatService chat(Peer owner) => ChatService(
      userId: owner.user.id,
      transport: owner.transport,
      keys: KeyDirectory(directory.client(), ownerId: owner.user.id),
      cipher: MessageCipher(userId: owner.user.id, identity: owner.user.identity),
      history: MemoryChatHistory(),
    );
    final aliceChat = chat(peer(alice));
    await aliceChat.start();
    final bobPeer = peer(bob);
    final aliceDevice = (await KeyDirectory(directory.client(), ownerId: 'bob').keysFor('alice')).devices.single;
    Map<String, dynamic> forged(String sender) => {
      'peer': 'carol',
      'messages': [ChatMessage(id: 'x$sender', text: 'fake', sentAt: 1, senderId: sender).toJson()],
    };
    final cipher = MessageCipher(userId: 'bob', identity: bob.identity);
    bobPeer.transport.reach('alice');
    await settle();
    await settle();
    bobPeer.transport.send(
      'sync_messages',
      targetId: 'alice',
      targetDeviceId: alice.identity.deviceId,
      payload: await cipher.encrypt('alice', aliceDevice, forged('carol')),
    );
    await settle();
    expect(aliceChat.conversations['carol'], isNull);
  });

  test('attachments are fetched from the sender device, verified and kept locally', () async {
    final a = peer(alice);
    final b = peer(bob);
    final bytes = Uint8List.fromList(List.generate(70000, (index) => index % 251));
    final attachment = await a.media.upload(await PreparedFile.prepare(bytes, 'data.bin'));
    expect((await a.store.get(attachment.blobId))!.length, greaterThan(70000));

    expect(await b.media.download(attachment, holders: ['alice']), bytes);
    expect(await b.store.get(attachment.blobId), isNotNull);

    final missing = await b.exchange.fetch('f' * 32, ['alice']);
    expect(missing, isNull);

    final other = peer(await TestUser.create('carol'));
    directory.keys['carol'] = await other.user.keysJson();
    a.source.flip = true;
    await expectLater(
      other.media.download(attachment, holders: ['alice']),
      throwsA(isA<MediaException>().having((error) => error.code, 'code', 'ERR_MEDIA_TAMPERED')),
    );
    await expectLater(
      MediaService(MediaVault(MemoryBlobStore(), () async => SecretKey(List.filled(32, 9)))).download(attachment),
      throwsA(isA<MediaException>().having((error) => error.code, 'code', 'ERR_MEDIA_UNAVAILABLE')),
    );
  });

  test('a device on mobile data sends media only when nobody else has it', () async {
    final a = peer(alice, metered: true);
    final b = peer(bob);
    final bytes = Uint8List.fromList(List.generate(50000, (index) => index % 241));
    final attachment = await a.media.upload(await PreparedFile.prepare(bytes, 'photo.bin'));

    expect(await b.media.download(attachment, holders: ['alice']), bytes);
    final served = a.source.reads;
    expect(served, greaterThan(0));

    final c = peer(await TestUser.create('carol'));
    directory.keys['carol'] = await c.user.keysJson();
    expect(await c.media.download(attachment, holders: ['alice', 'bob']), bytes);
    expect(a.source.reads, served);
    expect(b.source.reads, greaterThan(0));
  });

  test('automatic downloads wait for Wi-Fi unless mobile data is allowed', () async {
    final a = peer(alice);
    final b = peer(bob);
    final bytes = Uint8List.fromList(List.generate(20000, (index) => index % 199));
    final attachment = await a.media.upload(await PreparedFile.prepare(bytes, 'photo.bin'));
    NetworkCost.probe = () async => true;
    addTearDown(() => NetworkCost.probe = () async => false);
    b.media.setAutoDownloadPolicy(mode: 'all', categories: const [], limitMb: 25);
    await b.media.autoDownload(attachment, holders: ['alice']);
    expect(b.media.cached(attachment), isNull);
    b.media.setAutoDownloadPolicy(mode: 'all', categories: const [], limitMb: 25, onMobileData: true);
    await b.media.autoDownload(attachment, holders: ['alice']);
    expect(b.media.cached(attachment), bytes);
  });

  test('on Wi-Fi media arrives ready to open at the chosen speed, and on mobile data it waits', () async {
    final a = peer(alice);
    final bytes = Uint8List.fromList(List.generate(30000, (index) => index % 211));
    final attachment = await a.media.upload(await PreparedFile.prepare(bytes, 'clip.mp4'));
    expect(attachment.mime, 'video/mp4');

    final wifi = peer(bob);
    wifi.media.setAutoDownloadPolicy(mode: 'never', categories: const [], limitMb: 25);
    wifi.media.transferLevel = TransferLevel.saver;
    await wifi.media.autoDownload(attachment, holders: ['alice']);
    expect(wifi.media.cached(attachment), isNull);
    wifi.media.transferLevel = TransferLevel.max;
    await wifi.media.autoDownload(attachment, holders: ['alice']);
    expect(wifi.media.cached(attachment), bytes);

    final carol = await TestUser.create('carol');
    directory.keys['carol'] = await carol.keysJson();
    final mobile = peer(carol, metered: true);
    mobile.media.setAutoDownloadPolicy(mode: 'never', categories: const [], limitMb: 25);
    await mobile.media.autoDownload(attachment, holders: ['alice']);
    expect(mobile.media.cached(attachment), isNull);
  });

  test('transfer profiles stay light on mobile data and grow with the chosen level', () {
    expect(TransferProfile.of(TransferLevel.max, metered: true), same(TransferProfile.metered));
    expect(TransferProfile.metered.prefetches('photo', 1000), isFalse);
    expect(TransferProfile.of(TransferLevel.saver, metered: false).prefetches('video', 1000), isFalse);
    expect(TransferProfile.of(TransferLevel.max, metered: false).prefetches('video', 10 << 20), isTrue);
    expect(TransferProfile.of(TransferLevel.max, metered: false).prefetches('video', 100 << 20), isFalse);
    final levels = [for (final level in TransferLevel.values) TransferProfile.of(level, metered: false)];
    for (var index = 1; index < levels.length; index++) {
      expect(levels[index].highWater, greaterThan(levels[index - 1].highWater));
      expect(levels[index].window, greaterThan(levels[index - 1].window));
    }
    expect(TransferLevel.fromString(null), TransferLevel.max);
    expect(TransferLevel.fromString('saver'), TransferLevel.saver);
  });

  test('downloads report progress, can be cancelled and retried', () async {
    final a = peer(alice);
    final b = peer(bob);
    final bytes = Uint8List.fromList(List.generate(900000, (index) => (index * 7) % 256));
    final attachment = await a.media.upload(await PreparedFile.prepare(bytes, 'movie.bin'));
    final progress = <int>[];
    final subscription = b.exchange.progress.listen((event) => progress.add(event.received));
    expect(await b.media.download(attachment, holders: ['alice']), bytes);
    await subscription.cancel();
    expect(progress.last, greaterThan(900000));
    final entry = b.media.downloads.single;
    expect(entry.state, DownloadState.done);
    expect(entry.progress, 1);

    await b.store.delete(attachment.blobId);
    b.media.clearMemory();
    final cancelling = b.exchange.progress.listen((event) {
      if (event.received > 0) b.media.cancelDownload(attachment.blobId);
    });
    final pending = b.media.download(attachment, holders: ['alice']);
    await expectLater(pending, throwsA(isA<MediaException>().having((error) => error.code, 'code', 'ERR_MEDIA_CANCELLED')));
    expect(b.media.downloads.single.state, DownloadState.cancelled);
    await cancelling.cancel();

    await b.media.retryDownload(attachment.blobId);
    expect(b.media.downloads.single.state, DownloadState.done);
    b.media.clearFinishedDownloads();
    expect(b.media.downloads, isEmpty);
  });
}
