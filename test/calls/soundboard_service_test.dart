import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/calls/services/soundboard_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_test.dart' show Directory, TestUser;
import '../support/loopback.dart';

Future<void> settle() async {
  for (var round = 0; round < 40; round++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late Directory directory;
  late RelayHub hub;
  late TestUser alice;
  late TestUser bob;
  late TestUser eve;
  late LoopbackNetwork network;
  final transports = <PeerTransport>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    alice = await TestUser.create('alice');
    bob = await TestUser.create('bob');
    eve = await TestUser.create('eve');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson()
      ..keys['eve'] = await eve.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
    transports.clear();
  });

  Future<void> link(int from, String user, String device) async {
    transports[from].reach(user);
    await settle();
  }

  SoundboardService board(TestUser user, List<CallPeer> Function() peers, List<(Uint8List, String, String)> played) {
    final relay = hub.join(user.id, user.identity.deviceId);
    final transport = PeerTransport(
      userId: user.id,
      relay: relay,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      connector: LoopbackConnector(network),
      ice: () async => const IceConfig(),
    );
    transports.add(transport);
    return SoundboardService(
      userId: user.id,
      transport: transport,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      peers: peers,
      onPlay: (bytes, name, from) => played.add((bytes, name, from)),
    );
  }

  Uint8List sound(int length) => Uint8List.fromList([for (var index = 0; index < length; index++) (index * 31) & 0xFF]);

  test('a large sound reaches the other person in parts, then only the play signal is sent', () async {
    final heardByBob = <(Uint8List, String, String)>[];
    final a = board(alice, () => [('bob', bob.identity.deviceId)], []);
    final b = board(bob, () => [('alice', alice.identity.deviceId)], heardByBob);
    await link(0, 'bob', bob.identity.deviceId);
    final bytes = sound(250000);
    expect(await a.play(bytes, 'Buzina'), isTrue);
    await settle();
    expect(heardByBob, hasLength(1));
    expect(heardByBob.single.$1, bytes);
    expect(heardByBob.single.$2, 'Buzina');
    expect(heardByBob.single.$3, 'alice');
    expect(hub.relayed.where((event) => event.type.startsWith('call_sfx')), isEmpty);
    expect(await a.play(bytes, 'Buzina'), isTrue);
    await settle();
    expect(heardByBob, hasLength(2));
    await a.dispose();
    await b.dispose();
  });

  test('a sound reaches someone whose direct link was not open yet', () async {
    final heardByBob = <(Uint8List, String, String)>[];
    final a = board(alice, () => [('bob', bob.identity.deviceId)], []);
    final b = board(bob, () => [('alice', alice.identity.deviceId)], heardByBob);
    expect(await a.play(sound(5000), 'Boing'), isTrue);
    for (var round = 0; round < 10 && heardByBob.isEmpty; round++) {
      await settle();
    }
    expect(heardByBob.single.$2, 'Boing');
    await a.dispose();
    await b.dispose();
  });

  test('sounds from someone outside the call are ignored', () async {
    final heardByBob = <(Uint8List, String, String)>[];
    final e = board(eve, () => [('bob', bob.identity.deviceId)], []);
    final b = board(bob, () => [('alice', alice.identity.deviceId)], heardByBob);
    await link(0, 'bob', bob.identity.deviceId);
    await e.play(sound(2000), 'Spam');
    await settle();
    expect(heardByBob, isEmpty);
    await e.dispose();
    await b.dispose();
  });

  test('sounds above the size limit are refused', () async {
    final a = board(alice, () => [('bob', bob.identity.deviceId)], []);
    expect(await a.play(sound(SoundboardService.maxBytes + 1), 'Big'), isFalse);
    expect(hub.relayed, isEmpty);
    await a.dispose();
  });
}
