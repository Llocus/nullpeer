import 'dart:async';

import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/realtime/realtime_client.dart';
import 'package:nullpeer/features/calls/models/call.dart';
import 'package:nullpeer/features/calls/services/call_media.dart';
import 'package:nullpeer/features/calls/services/call_service.dart';
import 'package:nullpeer/features/calls/services/peer_volumes.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_test.dart' show Directory, TestUser;
import '../support/loopback.dart';

class FakeLink implements CallLink {
  FakeLink(this.video);

  final bool video;
  final _states = StreamController<CallLinkState>.broadcast();
  final _screen = StreamController<void>.broadcast();
  bool microphone = true;
  bool camera = false;
  bool screen = false;
  bool deafened = false;
  bool closed = false;
  String? remoteOffer;
  String? remoteAnswer;

  void connect() => Timer.run(() {
    if (!_states.isClosed) _states.add(CallLinkState.connected);
  });

  void fail() => _states.add(CallLinkState.failed);

  @override
  Stream<CallLinkState> get states => _states.stream;

  @override
  Stream<void> get screenEnded => _screen.stream;

  @override
  Future<String> offer() async => 'offer-sdp';

  @override
  Future<String> answer(String offer) async {
    remoteOffer = offer;
    connect();
    return 'answer-sdp';
  }

  @override
  Future<void> complete(String answer) async {
    remoteAnswer = answer;
    connect();
  }

  @override
  Future<void> setMicrophone(bool enabled) async => microphone = enabled;

  @override
  Future<bool> setCamera(bool enabled) async {
    camera = enabled;
    return true;
  }

  @override
  Future<bool> setScreen(bool enabled) async {
    screen = enabled;
    return true;
  }

  @override
  void setDeafened(bool value) => deafened = value;

  double voiceVolume = 1.0;
  double streamVolume = 1.0;

  @override
  Future<void> setVolume(double value) async => voiceVolume = value;

  @override
  Future<void> setStreamVolume(double value) async => streamVolume = value;

  @override
  Widget localView() => const SizedBox();

  @override
  Widget remoteView({required bool contain}) => const SizedBox();

  @override
  Future<void> close() async {
    closed = true;
    await _states.close();
    await _screen.close();
  }
}

class FakePeer implements PeerMedia {
  bool refuse = false;
  final _states = StreamController<CallLinkState>.broadcast();
  bool closed = false;
  String? remoteOffer;
  String? remoteAnswer;

  void _connect() => Timer.run(() {
    if (!_states.isClosed) _states.add(CallLinkState.connected);
  });

  @override
  Stream<CallLinkState> get states => _states.stream;

  @override
  Future<String> offer() async => 'group-offer';

  @override
  Future<String> answer(String offer) async {
    if (refuse) throw StateError('refused');
    remoteOffer = offer;
    _connect();
    return 'group-answer';
  }

  @override
  Future<void> complete(String answer) async {
    remoteAnswer = answer;
    _connect();
  }

  double volume = 1.0;

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  double streamVolume = 1.0;

  @override
  Future<void> setStreamVolume(double value) async => streamVolume = value;

  AudioLevels levels = (incoming: 0.0, outgoing: 0.0);

  @override
  Future<AudioLevels> audioLevels() async => levels;

  @override
  Widget view({required bool contain}) => const SizedBox();

  @override
  Future<void> close() async {
    closed = true;
    await _states.close();
  }
}

class FakeLocal implements LocalMedia {
  FakeLocal(this.video);

  bool video;
  bool microphone = true;
  bool screen = false;
  bool deafened = false;
  bool closed = false;
  bool refuse = false;
  final peers = <FakePeer>[];
  final _screen = StreamController<void>.broadcast();

  @override
  Stream<void> get screenEnded => _screen.stream;

  @override
  Future<PeerMedia> connect(IceConfig ice) async {
    final peer = FakePeer()..refuse = refuse;
    peers.add(peer);
    return peer;
  }

  @override
  Future<void> setMicrophone(bool enabled) async => microphone = enabled;

  @override
  Future<bool> setCamera(bool enabled) async {
    video = enabled;
    return true;
  }

  @override
  Future<bool> setScreen(bool enabled) async {
    screen = enabled;
    return true;
  }

  @override
  void setDeafened(bool value) => deafened = value;

  @override
  Widget view() => const SizedBox();

  @override
  Future<void> close() async {
    closed = true;
    for (final peer in peers) {
      await peer.close();
    }
    await _screen.close();
  }
}

class FakeMedia implements CallMedia {
  final links = <FakeLink>[];
  final locals = <FakeLocal>[];
  bool fail = false;

  @override
  Future<LocalMedia> local({required bool video}) async {
    if (fail) throw const CallMediaException('microphone');
    final local = FakeLocal(video);
    locals.add(local);
    return local;
  }

  @override
  bool get canShareScreen => true;

  @override
  Future<CallLink> open(IceConfig ice, {required bool video}) async {
    if (fail) throw const CallMediaException('microphone');
    final link = FakeLink(video);
    links.add(link);
    return link;
  }
}

class Device {
  Device(this.user, this.relay, this.transport, this.media, this.calls);

  final TestUser user;
  final RelayEndpoint relay;
  final PeerTransport transport;
  final FakeMedia media;
  final CallService calls;
  final records = <CallRecord>[];
  final ends = <CallEndReason>[];
}

Future<void> pump([int rounds = 4]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;
  late TestUser alice;
  late TestUser bob;

  Device device(TestUser user, {Duration ring = const Duration(seconds: 5), bool Function(String)? silenced, AudioDefaults? defaults, PeerVolumes? volumes}) {
    final relay = hub.join(user.id, user.identity.deviceId);
    final transport = PeerTransport(
      userId: user.id,
      relay: relay,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      connector: LoopbackConnector(network),
      ice: () async => const IceConfig(),
    );
    final media = FakeMedia();
    late final Device created;
    final calls = CallService(
      userId: user.id,
      transport: transport,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      media: media,
      ice: () async => const IceConfig(),
      openDevices: transport.openDevices,
      silenced: silenced,
      onRecord: (record) => created.records.add(record),
      audioDefaults: defaults == null ? null : () => defaults,
      ringTimeout: ring,
      linkWait: const Duration(seconds: 2),
      volumes: volumes,
    );
    created = Device(user, relay, transport, media, calls);
    calls.ended.listen((ended) => created.ends.add(ended.reason));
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

  test('a voice call rings, connects over the direct link, shares state and hangs up', () async {
    final a = device(alice);
    final b = device(bob);
    expect(await a.calls.start('bob', CallKind.voice), isTrue);
    expect(a.calls.call!.phase, CallPhase.outgoing);
    expect(hub.relayed.where((event) => event.type == 'call_request').single.payload, isNot(contains('kind')));
    await pump();
    expect(b.calls.call?.phase, CallPhase.incoming);
    expect(b.calls.call?.peerId, 'alice');

    expect(await b.calls.accept(), isTrue);
    await pump();
    expect(a.calls.call!.phase, CallPhase.active);
    expect(b.calls.call!.phase, CallPhase.active);
    expect(a.media.links.single.remoteOffer, 'offer-sdp');
    expect(b.media.links.single.remoteAnswer, 'answer-sdp');
    expect(hub.relayed.map((event) => event.type).toSet(), {'call_request', 'p2p_signal'});

    await a.calls.setMicrophone(false);
    await a.calls.setCamera(true);
    await pump();
    expect(a.media.links.single.microphone, isFalse);
    expect(b.calls.call!.remoteMicOff, isTrue);
    expect(b.calls.call!.remoteVideo, isTrue);

    await b.calls.hangUp();
    await pump();
    expect(a.calls.call, isNull);
    expect(b.calls.call, isNull);
    expect(a.ends, [CallEndReason.remoteHangUp]);
    expect(a.records.single.result, CallResult.answered);
    expect(a.records.single.outgoing, isTrue);
    expect(b.records.single.result, CallResult.answered);
    expect(a.media.links.single.closed && b.media.links.single.closed, isTrue);
  });

  test('the volume chosen for a friend applies to their voice and stream in every call and follows changes', () async {
    final volumes = PeerVolumes()
      ..setVoice('bob', 1.8)
      ..setStream('bob', 0.4)
      ..setVoice('carol', 0.1);
    final a = device(alice, volumes: volumes);
    final b = device(bob);
    expect(await a.calls.start('bob', CallKind.voice), isTrue);
    await pump();
    expect(await b.calls.accept(), isTrue);
    await pump();
    final link = a.media.links.single;
    expect((link.voiceVolume, link.streamVolume), (1.8, 0.4));
    expect((b.media.links.single.voiceVolume, b.media.links.single.streamVolume), (1.0, 1.0));

    volumes.setVoice('bob', 2.0);
    volumes.setStream('bob', 0.0);
    volumes.setVoice('carol', 1.5);
    await pump();
    expect((link.voiceVolume, link.streamVolume), (2.0, 0.0));
    await a.calls.hangUp();
    await pump();

    expect(await b.calls.start('alice', CallKind.voice), isTrue);
    await pump();
    expect(await a.calls.accept(), isTrue);
    await pump();
    expect((a.media.links.last.voiceVolume, a.media.links.last.streamVolume), (2.0, 0.0));
    await a.calls.hangUp();
    await pump();
  });

  test('saved microphone and headset choices apply before the call connects', () async {
    final a = device(alice, defaults: (micOff: true, deafened: false));
    final b = device(bob, defaults: (micOff: false, deafened: true));
    expect(await a.calls.start('bob', CallKind.voice), isTrue);
    await pump();
    expect(await b.calls.accept(), isTrue);
    await pump();
    expect(a.calls.call!.phase, CallPhase.active);
    expect(a.media.links.single.microphone, isFalse);
    expect(a.calls.call!.micOff, isTrue);
    expect(a.calls.call!.deafened, isFalse);
    expect(b.media.links.single.deafened, isTrue);
    expect(b.media.links.single.microphone, isTrue);
    expect(b.calls.call!.deafened, isTrue);
    expect(b.calls.call!.remoteMicOff, isTrue);
    await a.calls.hangUp();
    await pump();
  });

  test('declining, not answering and muted callers end with the right records', () async {
    final a = device(alice, ring: const Duration(milliseconds: 600));
    final b = device(bob, ring: const Duration(milliseconds: 600));
    await a.calls.start('bob', CallKind.video);
    await pump();
    await b.calls.decline();
    await pump();
    expect(a.calls.call, isNull);
    expect(a.records.last.result, CallResult.declined);
    expect(b.records.last.result, CallResult.declined);

    await a.calls.start('bob', CallKind.voice);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(a.calls.call, isNull);
    expect(b.calls.call, isNull);
    expect(a.records.last.result, CallResult.canceled);
    expect(b.records.last.result, CallResult.missed);

    final c = device(await bob.addDevice('lin_bob_muted'), silenced: (_) => true);
    directory.keys['bob'] = await bob.keysJson();
    await a.calls.start('bob', CallKind.voice);
    await pump();
    expect(c.calls.call, isNull);
    expect(c.records.single.result, CallResult.missed);
    await a.calls.hangUp();
  });

  test('answering on one device stops the others and caller cancellation stops ringing', () async {
    final a = device(alice);
    final phone = device(bob);
    final laptop = device(await bob.addDevice('lin_bob_laptop'));
    directory.keys['bob'] = await bob.keysJson();
    phone.transport.reach('bob');
    await a.calls.start('bob', CallKind.voice);
    await pump(6);
    expect(phone.calls.call?.ringing, isTrue);
    expect(laptop.calls.call?.ringing, isTrue);
    await laptop.calls.accept();
    await pump(6);
    expect(phone.calls.call, isNull);
    expect(phone.ends, [CallEndReason.answeredElsewhere]);
    expect(laptop.calls.call?.phase, CallPhase.active);
    await a.calls.hangUp();
    await pump();

    await a.calls.start('bob', CallKind.voice);
    await pump(6);
    expect(phone.calls.call?.ringing, isTrue);
    await a.calls.hangUp();
    await pump(6);
    expect(phone.calls.call, isNull);
    expect(phone.records.last.result, CallResult.missed);
  });

  test('busy callees, forged and replayed invitations are handled safely', () async {
    final a = device(alice);
    final b = device(bob);
    final carol = await TestUser.create('carol');
    directory.keys['carol'] = await carol.keysJson();
    final c = device(carol);
    await a.calls.start('bob', CallKind.voice);
    await pump();
    expect(b.calls.call?.peerId, 'alice');
    await c.calls.start('bob', CallKind.voice);
    await pump(6);
    expect(c.calls.call, isNull);
    expect(c.ends, [CallEndReason.busy]);
    expect(b.calls.call?.peerId, 'alice');
    await a.calls.hangUp();
    await pump();

    final request = hub.relayed.where((event) => event.type == 'call_request' && event.senderId == 'alice').first;
    b.relay.inject(RealtimeEvent(type: 'call_request', senderId: 'alice', senderDeviceId: alice.identity.deviceId, payload: request.payload));
    b.relay.inject(RealtimeEvent(type: 'call_request', senderId: 'carol', senderDeviceId: carol.identity.deviceId, payload: request.payload));
    final bobDevice = (await KeyDirectory(directory.client(), ownerId: 'alice').keysFor('bob')).devices.single;
    final stale = await MessageCipher(
      userId: 'alice',
      identity: alice.identity,
    ).encrypt('bob', bobDevice, {'call': 'ab' * 12, 'kind': 'voice', 'at': DateTime.now().subtract(const Duration(minutes: 10)).millisecondsSinceEpoch});
    b.relay.inject(
      RealtimeEvent(
        type: 'call_request',
        senderId: 'alice',
        senderDeviceId: alice.identity.deviceId,
        payload: {
          'devices': {bob.identity.deviceId: stale},
        },
      ),
    );
    await pump();
    expect(b.calls.call, isNull);
  });

  test('a microphone failure declines instead of hanging', () async {
    final a = device(alice);
    final b = device(bob);
    b.media.fail = true;
    await a.calls.start('bob', CallKind.voice);
    await pump();
    expect(await b.calls.accept(), isFalse);
    await pump();
    expect(b.calls.call, isNull);
    expect(a.calls.call, isNull);
    expect(a.records.last.result, CallResult.declined);
  });
}
