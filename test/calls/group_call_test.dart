import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/features/calls/models/call.dart';
import 'package:nullpeer/features/calls/services/call_service.dart';
import 'package:nullpeer/features/calls/services/group_call_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_test.dart' show Directory, TestUser;
import '../support/loopback.dart';
import 'call_service_test.dart' show FakeMedia, FakePeer;

const group = 'grp_0123456789abcdef01234567';

class Member {
  Member(this.user, this.media, this.calls, this.oneToOne);

  final TestUser user;
  final FakeMedia media;
  final GroupCallService calls;
  final CallService oneToOne;
  final records = <CallRecord>[];
  AudioDefaults? defaults;
}

Future<void> pump([int rounds = 8]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;
  final members = {
    group: ['alice', 'bob', 'carol', 'dave'],
  };

  Member member(TestUser user) {
    final transport = PeerTransport(
      userId: user.id,
      relay: hub.join(user.id, user.identity.deviceId),
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      connector: LoopbackConnector(network),
      ice: () async => const IceConfig(),
    );
    final media = FakeMedia();
    late final Member created;
    final oneToOne = CallService(
      userId: user.id,
      transport: transport,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      media: media,
      ice: () async => const IceConfig(),
      openDevices: transport.openDevices,
    );
    final calls = GroupCallService(
      userId: user.id,
      transport: transport,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      media: media,
      ice: () async => const IceConfig(),
      openDevices: transport.openDevices,
      members: (id) => (members[id] ?? const <String>[]).contains(user.id)
          ? [
              for (final member in members[id]!)
                if (member != user.id) member,
            ]
          : const [],
      busy: () => oneToOne.call != null,
      onRecord: (record) => created.records.add(record),
      audioDefaults: () => created.defaults ?? (micOff: false, deafened: false),
      linkWait: const Duration(seconds: 2),
    );
    created = Member(user, media, calls, oneToOne);
    return created;
  }

  late Member a;
  late Member b;
  late Member c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final alice = await TestUser.create('alice');
    final bob = await TestUser.create('bob');
    final carol = await TestUser.create('carol');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson()
      ..keys['carol'] = await carol.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
    a = member(alice);
    b = member(bob);
    c = member(carol);
  });

  test('everyone who joins connects directly to everyone else', () async {
    expect(await a.calls.start(group, CallKind.voice), isTrue);
    await pump();
    expect(b.calls.call?.ringing, isTrue);
    expect(c.calls.call?.ringing, isTrue);
    expect(b.oneToOne.call, isNull);

    expect(await b.calls.join(), isTrue);
    await pump();
    expect(await c.calls.join(), isTrue);
    await pump();
    for (final member in [a, b, c]) {
      expect(member.calls.call!.participants.values.where((participant) => participant.connected).length, 2, reason: member.user.id);
    }
    expect(a.calls.call!.startedAt, greaterThan(0));

    await b.calls.setMicrophone(false);
    await pump();
    expect(a.calls.call!.participants.values.firstWhere((participant) => participant.userId == 'bob').micOff, isTrue);
    expect(b.media.locals.single.microphone, isFalse);

    await c.calls.leave();
    await pump();
    expect(c.calls.call, isNull);
    expect(c.records.single.peerId, group);
    expect(c.records.single.result, CallResult.answered);
    expect(a.calls.call!.participants.values.map((participant) => participant.userId), ['bob']);
    expect(c.media.locals.single.closed, isTrue);
  });

  test('each person in a group call plays at the volume chosen for them and follows changes', () async {
    a.calls.volumes
      ..setVoice('bob', 1.7)
      ..setStream('carol', 0.3);
    expect(await a.calls.start(group, CallKind.voice), isTrue);
    await pump();
    expect(await b.calls.join(), isTrue);
    await pump();
    expect(await c.calls.join(), isTrue);
    await pump();
    FakePeer peerOf(String user) => a.calls.peer(a.calls.call!.participants.values.firstWhere((participant) => participant.userId == user).key)! as FakePeer;
    expect((peerOf('bob').volume, peerOf('bob').streamVolume), (1.7, 1.0));
    expect((peerOf('carol').volume, peerOf('carol').streamVolume), (1.0, 0.3));

    a.calls.volumes.setVoice('carol', 0.0);
    await pump();
    expect(peerOf('carol').volume, 0.0);
    expect(peerOf('bob').volume, 1.7);
    for (final member in [b, c]) {
      for (final peer in member.media.locals.single.peers) {
        expect((peer.volume, peer.streamVolume), (1.0, 1.0));
      }
    }
  });

  test('saved microphone and headset choices apply when joining', () async {
    b.defaults = (micOff: true, deafened: true);
    expect(await a.calls.start(group, CallKind.voice), isTrue);
    await pump();
    expect(await b.calls.join(), isTrue);
    await pump();
    expect(b.calls.call!.micOff, isTrue);
    expect(b.calls.call!.deafened, isTrue);
    expect(b.media.locals.single.microphone, isFalse);
    expect(b.media.locals.single.deafened, isTrue);
    expect(a.calls.call!.participants.values.firstWhere((participant) => participant.userId == 'bob').micOff, isTrue);
    expect(a.media.locals.single.microphone, isTrue);
    await b.calls.leave();
    await a.calls.leave();
    await pump();
  });

  test('declining stops ringing and the call can still be joined while it runs', () async {
    await a.calls.start(group, CallKind.video);
    await pump();
    await b.calls.decline();
    expect(b.calls.call, isNull);
    expect(b.records.single.result, CallResult.declined);
    expect(b.calls.rooms[group]?.kind, CallKind.video);

    expect(await b.calls.join(groupId: group), isTrue);
    await pump();
    expect(b.calls.call!.participants.values.single.userId, 'alice');
    expect(b.calls.call!.participants.values.single.connected, isTrue);
  });

  test('outsiders cannot ring a group and a busy member records a missed call', () async {
    members['grp_ffffffffffffffffffffffff'] = ['carol', 'dave'];
    expect(await c.calls.start('grp_ffffffffffffffffffffffff', CallKind.voice), isTrue);
    await pump();
    expect(a.calls.call, isNull);
    expect(a.calls.rooms, isEmpty);
    await c.calls.leave();

    await b.oneToOne.start('carol', CallKind.voice);
    await a.calls.start(group, CallKind.voice);
    await pump();
    expect(b.calls.call, isNull);
    expect(b.records.single.result, CallResult.missed);
  });
}
