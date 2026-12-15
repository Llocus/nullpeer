import 'dart:async';
import 'dart:convert';

import 'package:nullpeer/core/crypto/kdf.dart';
import 'package:nullpeer/core/crypto/master_key.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/sealed_documents.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/library/models/library_item.dart';
import 'package:nullpeer/features/servers/models/server.dart';
import 'package:nullpeer/features/servers/protocol/certificate.dart';
import 'package:nullpeer/features/servers/protocol/channel_message.dart';
import 'package:nullpeer/features/servers/protocol/invite_link.dart';
import 'package:nullpeer/features/servers/protocol/member_proof.dart';
import 'package:nullpeer/features/servers/protocol/server_state.dart';
import 'package:nullpeer/features/servers/services/server_node.dart';
import 'package:nullpeer/features/servers/services/server_voice.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';

import '../../calls/call_service_test.dart' show FakeMedia;

import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

const serverId = 'abcdef0123456789abcdef0123456789';

class Network {
  final Map<String, ServerNode> nodes = {};
  final Set<(String, String)> links = {};
  final List<(String, String, String, Map<String, dynamic>)> log = [];
  bool forgeNext = false;

  String userOf(String address) => nodes[address]?.link.userId ?? address;

  void connect(String a, String b) {
    links
      ..add((a, b))
      ..add((b, a));
    nodes[a]?.addCandidates([userOf(b)]);
    nodes[b]?.addCandidates([userOf(a)]);
  }

  void cut(String a, String b) {
    links
      ..remove((a, b))
      ..remove((b, a));
  }
}

class FakeLink implements ServerLink {
  FakeLink(this.userId, this.network, {String? address}) : address = address ?? userId;

  @override
  final String userId;
  final Network network;
  final String address;

  @override
  String get deviceId => 'device-$address';

  Iterable<String> _routes(String user) => network.links.where((link) => link.$1 == address && network.userOf(link.$2) == user).map((link) => link.$2);

  @override
  Stream<String> get ready => const Stream.empty();

  @override
  bool linked(String user) => _routes(user).isNotEmpty;

  @override
  void reach(Iterable<String> users) {}

  @override
  Future<bool> send(String user, String type, Map<String, dynamic> body) async {
    if (!linked(user)) return false;
    network.log.add((userId, user, type, jsonDecode(jsonEncode(body)) as Map<String, dynamic>));
    for (final route in _routes(user)) {
      final copy = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
      scheduleMicrotask(() => network.nodes[route]?.onFrame(userId, type, copy));
    }
    return true;
  }
}

class Person {
  Person(this.id, this.master);

  final String id;
  final MasterKey master;
  late String publicKey;
}

Future<void> settle() async {
  for (var round = 0; round < 40; round++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late MasterKey app;
  late String appKey;
  late Network network;
  late Person owner;
  late String serverKey;

  Future<JoinReceipt> receipt(Person person, {String day = '2026-11-16'}) async {
    final draft = JoinReceipt(serverId: serverId, userId: person.id, userPublicKey: person.publicKey, day: day, signature: '');
    return JoinReceipt(serverId: serverId, userId: person.id, userPublicKey: person.publicKey, day: day, signature: await app.sign(draft.signedText));
  }

  Future<Person> person(String id) async {
    final created = Person(id, MasterKey.generate());
    created.publicKey = await created.master.publicKey();
    return created;
  }

  Future<InviteAuthorization> invite(MasterKey signer, {int expires = 0}) async {
    final hash = 'ab' * 32;
    return InviteAuthorization(
      serverId: serverId,
      tokenHash: hash,
      expires: expires,
      signature: await signer.sign(InviteAuthorization.textFor(serverId, hash, expires)),
    );
  }

  Future<ServerNode> node(Person who, MemberProof proof, {ServerState? state, String? device, DateTime Function()? now}) async {
    final address = device ?? who.id;
    final created = ServerNode(
      config: ServerConfig(serverId: serverId, key: serverKey, ownerKey: owner.publicKey, public: false, receiptKey: appKey, proof: proof),
      link: FakeLink(who.id, network, address: address),
      documents: SealedDocuments(MemoryBlobStore(), () async => SecretKey(List.filled(32, who.id.length))),
      signer: who.master.sign,
      peerSource: (count) async => const [],
      initialState: state,
      maintenanceEvery: const Duration(hours: 1),
      now: now,
    );
    network.nodes[address] = created;
    await created.start();
    return created;
  }

  setUp(() async {
    app = MasterKey.generate();
    appKey = await app.publicKey();
    network = Network();
    owner = await person('owner');
    serverKey = base64Encode(Kdf.randomBytes(32));
  });

  Future<ServerState> initialState() async {
    final draft = ServerState.initial(serverId, ownerId: 'owner', text: 'general', voice: 'Lounge');
    return draft.signedBy(owner.publicKey, await owner.master.sign(draft.signedText));
  }

  test('members sync the state, history and nicknames through each other', () async {
    final alice = await person('alice');
    final bob = await person('bob');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    final bobNode = await node(bob, MemberProof(await receipt(bob), invite: authorization));

    await ownerNode.setNickname('Dono');
    await ownerNode.send('general', text: 'bem-vindos');
    network.connect('owner', 'alice');
    await settle();
    expect(aliceNode.synced, isTrue);
    expect(aliceNode.messages('general').single.text, 'bem-vindos');
    expect(aliceNode.members.map((member) => member.displayName), contains('Dono'));

    network.cut('owner', 'alice');
    network.connect('alice', 'bob');
    await settle();
    expect(bobNode.messages('general').single.text, 'bem-vindos');
    expect(bobNode.nicknameOf('owner'), 'Dono');

    network.connect('owner', 'alice');
    await settle();
    final sent = await bobNode.send('general', text: 'oi pessoal');
    await settle();
    expect(ownerNode.messages('general').map((message) => message.text), ['bem-vindos', 'oi pessoal']);
    await bobNode.edit('general', sent!.id, 'oi, pessoal!');
    await aliceNode.react('general', sent.id, '👍', on: true);
    await settle();
    final seen = ownerNode.messages('general').last;
    expect(seen.text, 'oi, pessoal!');
    expect(seen.edited, isTrue);
    expect(seen.reactions['👍'], {'alice'});
    expect(ownerNode.unread('general'), 1);
    ownerNode.markRead('general');
    expect(ownerNode.unread('general'), 0);
  });

  test('channels carry polls, stickers, contacts and locations, and count one vote per member', () async {
    final alice = await person('alice');
    final bob = await person('bob');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    final bobNode = await node(bob, MemberProof(await receipt(bob), invite: authorization));
    network
      ..connect('owner', 'alice')
      ..connect('alice', 'bob');
    await settle();

    const forged = PollContent(
      question: 'Pizza?',
      options: ['Sim', 'Não'],
      multiple: false,
      votes: {
        'bob': [1],
      },
    );
    final poll = await ownerNode.send('general', content: forged);
    await ownerNode.send('general', content: const StickerContent(builtin: 'meme_stonks'));
    await ownerNode.send(
      'general',
      content: const ContactContent(userId: 'alice', handle: 'alice', name: 'Alice'),
    );
    await ownerNode.send('general', content: const LocationContent(latitude: -23.5, longitude: -46.6, label: 'Praça'));
    expect(await ownerNode.send('general', content: const StickerContent()), isNull);
    expect(
      await ownerNode.send(
        'general',
        content: LocationContent(latitude: 1, longitude: 1, label: '', liveUntil: DateTime.now().millisecondsSinceEpoch + 60000),
      ),
      isNull,
    );
    await settle();

    final seen = bobNode.messages('general');
    expect(seen.map((message) => message.content.runtimeType), [PollContent, StickerContent, ContactContent, LocationContent]);
    expect((seen.first.content! as PollContent).votes, isEmpty);
    expect((seen[1].content! as StickerContent).builtin, 'meme_stonks');

    await bobNode.vote('general', poll!.id, [0]);
    await aliceNode.vote('general', poll.id, [1]);
    await bobNode.vote('general', poll.id, [1]);
    expect(await aliceNode.vote('general', poll.id, [0, 1]), isNull);
    expect(await aliceNode.vote('general', seen[1].id, [0]), isNull);
    await settle();
    final tally = ownerNode.messages('general').first.content! as PollContent;
    expect(tally.votes, {
      'alice': [1],
      'bob': [1],
    });
    expect(tally.votesFor(1), 2);

    await bobNode.vote('general', poll.id, []);
    await settle();
    expect((aliceNode.messages('general').first.content! as PollContent).votes, {
      'alice': [1],
    });
  });

  test('a second device of the same account syncs from the first one', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceProof = MemberProof(await receipt(alice), invite: authorization);
    final alicePc = await node(alice, aliceProof);
    network.connect('owner', 'alice');
    await settle();
    await ownerNode.send('general', text: 'bem-vindos');
    await alicePc.send('general', text: 'oi do pc');
    await settle();
    network.cut('owner', 'alice');

    final alicePhone = await node(alice, aliceProof, device: 'alice-phone');
    expect(alicePhone.synced, isFalse);
    network.links
      ..add(('alice', 'alice-phone'))
      ..add(('alice-phone', 'alice'));
    await alicePhone.maintain();
    await settle();
    expect(alicePhone.synced, isTrue);
    expect(alicePhone.messages('general').map((message) => message.text), ['bem-vindos', 'oi do pc']);

    await alicePhone.send('general', text: 'oi do celular');
    await settle();
    expect(alicePc.messages('general').last.text, 'oi do celular');
  });

  test('server profiles carry a photo, keep it across renames and reject bad photos', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    final photo = base64Encode(List.generate(300, (index) => index % 256));

    await ownerNode.setProfile(nickname: 'Dono', photo: photo);
    await ownerNode.setNickname('Dona');
    network.connect('owner', 'alice');
    await settle();
    final seen = aliceNode.memberOf('owner')!;
    expect(seen.nickname, 'Dona');
    expect(seen.photo, photo);
    expect(seen.photoBytes, hasLength(300));

    expect(await ownerNode.setProfile(photo: 'x' * (ServerPost.maxPhoto + 1)), isNull);
    expect(await ownerNode.setNickname('Dona'), isNull);
    await ownerNode.setProfile(photo: '');
    await settle();
    expect(aliceNode.memberOf('owner')!.photo, isEmpty);
    expect(aliceNode.memberOf('owner')!.nickname, 'Dona');

    expect(ServerPost.fromContent({'k': 'text', 't': 1, 'x': 'oi', 'p': photo}, id: 'a', channel: 'general', author: 'owner', seq: 1), isNull);
    expect(ServerPost.fromContent({'k': 'profile', 't': 1, 'p': 'not base64!'}, id: 'a', channel: '_profile', author: 'owner', seq: 1), isNull);
    expect(ServerPost.fromContent({'k': 'profile', 't': 1, 'p': photo}, id: 'a', channel: '_profile', author: 'owner', seq: 1)?.photo, photo);

    ownerNode.prune();
    expect(ownerNode.memberOf('owner')!.nickname, 'Dona');
  });

  test('outsiders, forged messages and banned members are kept out', () async {
    final alice = await person('alice');
    final mallory = await person('mallory');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    final selfInvite = await invite(mallory.master);
    final malloryNode = await node(mallory, MemberProof(await receipt(mallory), invite: selfInvite));
    network
      ..connect('owner', 'alice')
      ..connect('owner', 'mallory');
    await settle();
    expect(ownerNode.neighbors, {'alice'});
    expect(malloryNode.synced, isFalse);

    final first = await aliceNode.send('general', text: 'original');
    await settle();
    final forged = ChannelMessage(
      channel: 'general',
      author: 'alice',
      device: 'device-alice',
      seq: 2,
      previous: aliceNode.messages('general').isEmpty ? genesisHash : first!.id,
      body: 'x',
      signature: await mallory.master.sign('nope'),
    );
    await ownerNode.onFrame('alice', ServerFrames.message, {'s': serverId, 'm': forged.toJson()});
    expect(ownerNode.messages('general').map((message) => message.text), ['original']);

    await ownerNode.changeState((current) => current.next(bans: ['alice']));
    await settle();
    expect(ownerNode.neighbors, isEmpty);
    expect(ownerNode.members.map((member) => member.userId), isNot(contains('alice')));
    await aliceNode.send('general', text: 'still here?');
    await settle();
    expect(ownerNode.messages('general').map((message) => message.text), ['original']);
  });

  test('only the owner can change the server state and history survives a restart', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final documents = SealedDocuments(MemoryBlobStore(), () async => SecretKey(List.filled(32, 3)));
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceProof = MemberProof(await receipt(alice), invite: authorization);
    final aliceNode = ServerNode(
      config: ServerConfig(serverId: serverId, key: serverKey, ownerKey: owner.publicKey, public: false, receiptKey: appKey, proof: aliceProof),
      link: FakeLink('alice', network),
      documents: documents,
      signer: alice.master.sign,
      peerSource: (count) async => const [],
      maintenanceEvery: const Duration(hours: 1),
    );
    network.nodes['alice'] = aliceNode;
    await aliceNode.start();
    network.connect('owner', 'alice');
    await settle();
    expect(await aliceNode.changeState((current) => current.next(bans: ['owner'])), isFalse);
    final forgedDraft = ownerNode.state!.next(
      channels: [const ServerChannel(id: 'hack', name: 'hack')],
    );
    final forged = forgedDraft.signedBy(alice.publicKey, await alice.master.sign(forgedDraft.signedText));
    await ownerNode.onFrame('alice', ServerFrames.state, {'s': serverId, 'state': forged.toJson()});
    expect(ownerNode.channels.map((channel) => channel.id), ['general', 'lounge']);

    await ownerNode.changeState(
      (current) => current.next(
        channels: [
          ...current.channels,
          const ServerChannel(id: 'news', name: 'news'),
        ],
      ),
    );
    await ownerNode.send('news', text: 'novidade');
    await settle();
    expect(aliceNode.channels.map((channel) => channel.id), contains('news'));
    expect(aliceNode.messages('news').single.text, 'novidade');
    await aliceNode.stop();

    final restarted = ServerNode(
      config: aliceNode.config,
      link: FakeLink('alice', network),
      documents: documents,
      signer: alice.master.sign,
      peerSource: (count) async => const [],
      maintenanceEvery: const Duration(hours: 1),
    );
    await restarted.start();
    expect(restarted.messages('news').single.text, 'novidade');
    expect(restarted.state!.version, ownerNode.state!.version);
  });

  test('invite links carry the authorization and refuse private links without one', () async {
    final authorization = await invite(owner.master);
    final link = InviteLink(serverId: serverId, token: 'x' * 30, key: serverKey, ownerKey: owner.publicKey, public: false, authorization: authorization);
    final parsed = InviteLink.parse('Entre: ${link.toLink()} até mais')!;
    expect(parsed.authorization!.tokenHash, authorization.tokenHash);
    expect(parsed.key, serverKey);
    final bare = InviteLink(serverId: serverId, token: 'x' * 30, key: serverKey, ownerKey: owner.publicKey, public: false);
    expect(InviteLink.parse(bare.toLink()), isNull);
  });

  test('every server frame can travel over the direct channel', () {
    expect(PeerTransport.contentTypes.containsAll(ServerFrames.all), isTrue);
  });

  group('roles and moderation', () {
    late Person alice;
    late Person bob;
    late ServerNode ownerNode;
    late ServerNode aliceNode;
    late ServerNode bobNode;

    setUp(() async {
      alice = await person('alice');
      bob = await person('bob');
      final authorization = await invite(owner.master);
      ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
      aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
      bobNode = await node(bob, MemberProof(await receipt(bob), invite: authorization));
      network
        ..connect('owner', 'alice')
        ..connect('alice', 'bob')
        ..connect('owner', 'bob');
      await settle();
    });

    test('a moderator can ban members but not the owner, and cannot hand out roles', () async {
      expect((await ownerNode.setRole('alice', ServerRole.moderator)).$1, isTrue);
      await settle();
      expect(bobNode.roleOf('alice'), ServerRole.moderator);
      expect(aliceNode.can(Permission.kick), isTrue);
      expect((await aliceNode.setRole('bob', ServerRole.moderator)).$1, isFalse);
      expect(await aliceNode.ban('owner'), isFalse);
      expect(await aliceNode.ban('bob'), isTrue);
      await settle();
      expect(ownerNode.bannedUsers, ['bob']);
      expect(ownerNode.members.map((member) => member.userId), isNot(contains('bob')));
      expect(await aliceNode.unban('bob'), isTrue);
      await settle();
      expect(ownerNode.bannedUsers, isEmpty);
    });

    test('an admin can promote moderators but not admins, and forged escalations are refused', () async {
      await ownerNode.setRole('alice', ServerRole.admin);
      await settle();
      expect((await aliceNode.setRole('bob', ServerRole.admin)).$1, isFalse);
      expect((await aliceNode.setRole('bob', ServerRole.moderator)).$1, isTrue);
      await settle();
      expect(ownerNode.roleOf('bob'), ServerRole.moderator);
      final escalated = ownerNode.state!.next(bans: ['owner']);
      final forged = escalated.signedBy(alice.publicKey, await alice.master.sign(escalated.signedText), chain: ownerNode.state!.roleOf('alice'));
      await ownerNode.onFrame('alice', ServerFrames.state, {'s': serverId, 'state': forged.toJson()});
      expect(ownerNode.bannedUsers, isEmpty);
      final (demoted, previous) = await ownerNode.setRole('alice', ServerRole.member);
      expect(demoted, isTrue);
      expect(previous!.certificate.role, ServerRole.admin);
      await settle();
      expect(bobNode.roleOf('alice'), ServerRole.member);
      expect(aliceNode.can(Permission.kick), isFalse);
    });

    test('muted members cannot post and moderators can delete their messages', () async {
      final sent = await bobNode.send('general', text: 'spam');
      await settle();
      await ownerNode.setRole('alice', ServerRole.moderator);
      await settle();
      expect(await aliceNode.mute('bob', const Duration(minutes: 10)), isTrue);
      await settle();
      expect(bobNode.canWrite('general'), isFalse);
      expect(await bobNode.send('general', text: 'more spam'), isNull);
      await aliceNode.delete('general', sent!.id);
      await settle();
      expect(ownerNode.messages('general').single.deleted, isTrue);
      expect(await aliceNode.mute('bob', null), isTrue);
      await settle();
      expect(bobNode.canWrite('general'), isTrue);
    });

    test('private channels are readable only with the role, and losing the role rotates the key', () async {
      await ownerNode.setRole('alice', ServerRole.moderator);
      await settle();
      expect(await ownerNode.createChannel('staff', minRole: ServerRole.moderator), isTrue);
      await settle();
      final staff = ownerNode.channels.firstWhere((channel) => channel.name == 'staff');
      expect(aliceNode.canWrite(staff.id), isTrue);
      expect(bobNode.canRead(staff.id), isFalse);
      await ownerNode.send(staff.id, text: 'só a equipe');
      await settle();
      expect(aliceNode.messages(staff.id).single.text, 'só a equipe');
      expect(bobNode.messages(staff.id), isEmpty);

      await ownerNode.setRole('alice', ServerRole.member);
      await settle();
      expect(ownerNode.state!.channel(staff.id)!.keyGeneration, 2);
      await ownerNode.send(staff.id, text: 'depois da troca');
      await settle();
      expect(aliceNode.messages(staff.id).map((message) => message.text), ['só a equipe']);
      expect(aliceNode.canWrite(staff.id), isFalse);
      expect(ownerNode.messages(staff.id).length, 2);
    });

    test('roles are granted with the chosen permissions, never more than the granter has', () async {
      await ownerNode.setRole('alice', ServerRole.admin, permissions: Permission.kick | Permission.mute | Permission.manageRoles);
      await settle();
      expect(aliceNode.can(Permission.kick), isTrue);
      expect(aliceNode.can(Permission.createInvite), isFalse);
      expect(aliceNode.grantablePermissions, Permission.kick | Permission.mute | Permission.manageRoles);
      final (ok, _) = await aliceNode.setRole('bob', ServerRole.moderator, permissions: Permission.all);
      expect(ok, isTrue);
      await settle();
      expect(bobNode.permissionsOf('bob'), Permission.kick | Permission.mute | Permission.manageRoles);
    });

    test('custom roles have a name and color, open private channels and are managed only by those who can', () async {
      expect(await bobNode.saveCustomRole(name: 'Hacker', color: customRoleColors.first), isFalse);
      expect(await ownerNode.saveCustomRole(name: 'VIP', color: 0xFF123456), isFalse);
      expect(await ownerNode.saveCustomRole(name: 'VIP', color: customRoleColors[2]), isTrue);
      final vip = ownerNode.customRoles.single;
      expect(await ownerNode.createChannel('lounge vip', minRole: ServerRole.moderator, roles: [vip.id]), isTrue);
      final room = ownerNode.channels.firstWhere((channel) => channel.roles.contains(vip.id));
      expect(await bobNode.assignCustomRole('alice', vip.id), isFalse);
      expect(await ownerNode.assignCustomRole('alice', vip.id), isTrue);
      await settle();
      expect(aliceNode.customRoleOf('alice')?.name, 'VIP');
      expect(bobNode.customRoleOf('alice')?.color, customRoleColors[2]);
      expect(aliceNode.canRead(room.id), isTrue);
      expect(bobNode.canRead(room.id), isFalse);
      await ownerNode.send(room.id, text: 'bem-vindo, vip');
      await settle();
      expect(aliceNode.messages(room.id).single.text, 'bem-vindo, vip');
      expect(bobNode.messages(room.id), isEmpty);

      final generation = ownerNode.state!.channel(room.id)!.keyGeneration;
      expect(await ownerNode.deleteCustomRole(vip.id), isTrue);
      await settle();
      expect(aliceNode.customRoleOf('alice'), isNull);
      expect(aliceNode.canRead(room.id), isFalse);
      expect(ownerNode.state!.channel(room.id)!.keyGeneration, generation + 1);
    });
  });

  test('media channels keep a library only managers can change', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    expect(await ownerNode.createChannel('Filmes', kind: ChannelKind.media), isTrue);
    await settle();
    final channel = ownerNode.channels.firstWhere((item) => item.kind == ChannelKind.media).id;
    final movie = Attachment(
      blobId: 'e' * 32,
      key: base64Encode(List.filled(32, 5)),
      digest: 'f' * 64,
      name: 'trip.mp4',
      mime: 'video/mp4',
      size: 4096,
      kind: AttachmentKind.file,
    );
    expect(await ownerNode.send(channel, text: 'oi'), isNull);
    expect(await aliceNode.addMedia(channel, movie, MediaNotes.of(name: 'Mine')), isNull);
    expect(await ownerNode.addMedia(channel, movie, MediaNotes.of(name: 'Viagem', category: 'Férias', tags: ['praia', '#Sol'])), isNotNull);
    await settle();
    final item = aliceNode.mediaItems(channel).single;
    expect(item.notes.name, 'Viagem');
    expect(item.notes.tags, ['praia', 'sol']);
    expect(aliceNode.unread(channel), 0);

    expect(await aliceNode.editMedia(channel, item.id, MediaNotes.of(name: 'Hack')), isNull);
    await ownerNode.editMedia(channel, item.id, MediaNotes.of(name: 'Viagem 2024', description: 'Fotos da praia'));
    await settle();
    expect(aliceNode.mediaItems(channel).single.notes.name, 'Viagem 2024');
    expect(aliceNode.mediaItems(channel).single.notes.description, 'Fotos da praia');

    await aliceNode.delete(channel, item.id);
    await settle();
    expect(ownerNode.mediaItems(channel), hasLength(1));
    await ownerNode.delete(channel, item.id);
    await settle();
    expect(aliceNode.mediaItems(channel), isEmpty);
  });

  test('files posted in a channel reach other members and stay protected from cleanup', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    await settle();
    final file = Attachment(
      blobId: 'c' * 32,
      key: base64Encode(List.filled(32, 4)),
      digest: 'd' * 64,
      name: 'plan.pdf',
      mime: 'application/pdf',
      size: 2048,
      kind: AttachmentKind.file,
    );
    await ownerNode.send('general', text: 'o plano', attachment: file);
    await settle();
    final received = aliceNode.messages('general').single;
    expect(received.attachment, file);
    expect(received.text, 'o plano');
    expect(aliceNode.files().single.$2.attachment!.name, 'plan.pdf');
    expect(aliceNode.blobIds, {file.blobId});
    expect(ownerNode.ownBlobsSince(DateTime.now().subtract(const Duration(minutes: 1))), {file.blobId});
    expect(aliceNode.holdersFor('owner').first, 'owner');
    await ownerNode.delete('general', received.id);
    await settle();
    expect(aliceNode.files(), isEmpty);
    expect(aliceNode.blobIds, isEmpty);
  });

  test('voice rooms announce who is in them, connect the people inside and let them go', () async {
    final alice = await person('alice');
    final bob = await person('bob');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    final bobNode = await node(bob, MemberProof(await receipt(bob), invite: authorization));
    network
      ..connect('owner', 'alice')
      ..connect('alice', 'bob');
    await settle();
    final nodes = {'owner': ownerNode, 'alice': aliceNode, 'bob': bobNode};
    final ownerSounds = <String>[];
    ServerVoice voiceFor(String id, FakeMedia media, {bool Function()? busy, void Function(String)? onSound}) => ServerVoice(
      media: media,
      ice: () async => const IceConfig(),
      nodeOf: (_) => nodes[id],
      busy: busy,
      retryAfter: Duration.zero,
      onSound: onSound,
      levelEvery: const Duration(milliseconds: 20),
    );
    final ownerMedia = FakeMedia();
    final aliceMedia = FakeMedia();
    final ownerVoice = voiceFor('owner', ownerMedia, onSound: (s) => ownerSounds.add(s));
    final aliceVoice = voiceFor('alice', aliceMedia);
    final bobVoice = voiceFor('bob', FakeMedia(), busy: () => true);

    expect(await ownerVoice.join(serverId, 'general'), VoiceJoinError.missing);
    expect(await ownerVoice.join(serverId, 'lounge'), isNull);
    await settle();
    expect(bobNode.voiceIn('lounge').map((presence) => presence.userId), ['owner']);
    expect(await aliceVoice.join(serverId, 'lounge'), isNull);
    for (var round = 0; round < 5; round++) {
      await settle();
    }
    expect(ownerVoice.session!.connected, {'alice|device-alice'});
    expect(aliceVoice.session!.connected, {'owner|device-owner'});
    expect(bobNode.voiceIn('lounge').length, 2);
    expect(await bobVoice.join(serverId, 'lounge'), VoiceJoinError.busy);

    const game = ActivityContent(id: 'act_a1b2c3d4e5f6a1b2c3d4e5f6', kind: 'chess');
    expect(await bobNode.send('lounge', content: game), isNull);
    expect(await ownerNode.send('lounge', text: 'oi'), isNull);
    expect(await ownerNode.send('lounge', content: game), isNotNull);
    await settle();
    expect(aliceNode.roomActivity('lounge')?.activity?.id, game.id);
    expect(aliceNode.roomActivity('general'), isNull);
    expect(aliceNode.canPlay('lounge', 'alice'), isTrue);
    expect(aliceNode.canPlay('lounge', 'bob'), isFalse);
    expect(aliceNode.canPlay('general', 'bob'), isTrue);
    expect(aliceNode.unread('lounge'), 0);

    await aliceVoice.setMicrophone(false);
    await settle();
    expect(ownerNode.voiceOf('alice|device-alice')!.micOff, isTrue);
    expect(aliceMedia.locals.single.microphone, isFalse);

    ownerMedia.locals.single.peers.single.levels = (incoming: 0.4, outgoing: 0.3);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(ownerVoice.session!.speaking, {'alice|device-alice', 'owner|device-owner'});
    ownerMedia.locals.single.peers.single.levels = (incoming: 0.0, outgoing: 0.0);
    await Future<void>.delayed(ServerVoice.speakingHold + const Duration(milliseconds: 100));
    expect(ownerVoice.session!.speaking, isEmpty);

    await aliceVoice.setVolume('owner|device-owner', 1.5);
    expect(aliceVoice.volume('owner|device-owner'), 1.5);

    final modSuccess = await ownerNode.moderateVoice('alice');
    expect(modSuccess, isTrue);
    for (var round = 0; round < 5; round++) {
      await settle();
    }
    expect(aliceVoice.active, isFalse);

    await aliceVoice.leave();
    await settle();
    expect(ownerNode.voiceIn('lounge').map((presence) => presence.userId), ['owner']);
    expect(ownerVoice.session!.connected, isEmpty);
    expect(aliceMedia.locals.single.closed, isTrue);
    await ownerVoice.dispose();
    await settle();
    expect(bobNode.voiceIn('lounge'), isEmpty);
    expect(ownerSounds, contains('sounds/voice_joined.mp3'));
    expect(ownerSounds, contains('sounds/voice_left.mp3'));
  });

  test('a voice connection that never completes is dropped and tried again', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    await settle();
    final nodes = {'owner': ownerNode, 'alice': aliceNode};
    ServerVoice voiceFor(String id, FakeMedia media) => ServerVoice(
      media: media,
      ice: () async => const IceConfig(),
      nodeOf: (_) => nodes[id],
      retryAfter: Duration.zero,
      connectWithin: const Duration(milliseconds: 200),
    );
    final ownerMedia = FakeMedia();
    final aliceMedia = FakeMedia();
    final ownerVoice = voiceFor('owner', ownerMedia);
    final aliceVoice = voiceFor('alice', aliceMedia);
    expect(await ownerVoice.join(serverId, 'lounge'), isNull);
    ownerMedia.locals.single.refuse = true;
    expect(await aliceVoice.join(serverId, 'lounge'), isNull);
    for (var round = 0; round < 5; round++) {
      await settle();
    }
    expect(aliceVoice.session!.connected, isEmpty);
    final first = aliceMedia.locals.single.peers.first;
    ownerMedia.locals.single.refuse = false;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    for (var round = 0; round < 5; round++) {
      await settle();
    }
    expect(first.closed, isTrue);
    expect(aliceVoice.session!.connected, {'owner|device-owner'});
    expect(ownerVoice.session!.connected, {'alice|device-alice'});
    await aliceVoice.dispose();
    await ownerVoice.dispose();
  });

  test('a friend whose clock runs behind stays in the voice room between refreshes', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    var ownerClock = DateTime.now();
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState(), now: () => ownerClock);
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization), now: () => ownerClock.subtract(const Duration(seconds: 40)));
    network.connect('owner', 'alice');
    await settle();
    await aliceNode.announceVoice(channel: 'lounge');
    await settle();
    expect(ownerNode.voiceIn('lounge').map((presence) => presence.userId), ['alice']);
    ownerClock = ownerClock.add(ServerNode.voiceRefresh);
    expect(ownerNode.voiceIn('lounge').map((presence) => presence.userId), ['alice']);
    ownerClock = ownerClock.add(ServerNode.voiceExpiry);
    expect(ownerNode.voiceIn('lounge'), isEmpty);
  });

  test('forged voice presence is ignored', () async {
    final alice = await person('alice');
    final mallory = await person('mallory');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    await settle();
    final at = DateTime.now().millisecondsSinceEpoch;
    final draft = VoicePresence(userId: 'alice', deviceId: 'x', channel: 'lounge', at: at);
    final forged = VoicePresence(userId: 'alice', deviceId: 'x', channel: 'lounge', at: at, signature: await mallory.master.sign(draft.signedText(serverId)));
    await ownerNode.onFrame('alice', ServerFrames.voice, {'s': serverId, 'p': forged.toJson()});
    expect(ownerNode.voiceIn('lounge'), isEmpty);
  });

  test('two devices of the same person keep separate chains and both get through', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    await settle();
    await aliceNode.send('general', text: 'do celular');
    await settle();
    final body = 'outro aparelho';
    final signature = await alice.master.sign(ChannelMessage.textFor('general', 'alice', 'tablet', 1, genesisHash, body));
    final fromTablet = ChannelMessage(channel: 'general', author: 'alice', device: 'tablet', seq: 1, previous: genesisHash, body: body, signature: signature);
    await ownerNode.onFrame('alice', ServerFrames.message, {'s': serverId, 'm': fromTablet.toJson()});
    expect(ownerNode.messages('general').map((message) => message.text), ['do celular']);
    await ownerNode.maintain();
    final heads = network.log.where((entry) => entry.$3 == ServerFrames.hello && entry.$1 == 'owner').last.$4['h'] as Map;
    expect((heads['general'] as Map).keys, containsAll(['alice|device-alice', 'alice|tablet']));
  });

  test('history pruning trims oversized channel history and incomingPosts notifies on other members posts', () async {
    final alice = await person('alice');
    final authorization = await invite(owner.master);
    final ownerNode = await node(owner, MemberProof(await receipt(owner)), state: await initialState());
    final aliceNode = await node(alice, MemberProof(await receipt(alice), invite: authorization));
    network.connect('owner', 'alice');
    await settle();

    final received = <ServerPost>[];
    final sub = ownerNode.incomingPosts.listen(received.add);

    for (var i = 1; i <= 10; i++) {
      await aliceNode.send('general', text: 'Message $i');
      await settle();
    }

    expect(received.length, 10);
    expect(ownerNode.messages('general').length, 10);

    final pruned = ownerNode.prune(keepPerChannel: 4);
    expect(pruned, 6);
    expect(ownerNode.messages('general').length, 4);
    expect(ownerNode.messages('general').map((m) => m.text), ['Message 7', 'Message 8', 'Message 9', 'Message 10']);

    await sub.cancel();
  });

  test('a new server keeps its state across restarts without peers, and a device without it waits for the network', () async {
    final docs = SealedDocuments(MemoryBlobStore(), () async => SecretKey(List.filled(32, 7)));
    final ownerProof = MemberProof(await receipt(owner));
    final config = ServerConfig(serverId: serverId, key: serverKey, ownerKey: owner.publicKey, public: false, receiptKey: appKey, proof: ownerProof);
    ServerNode open(SealedDocuments documents, {ServerState? state}) => ServerNode(
      config: config,
      link: FakeLink(owner.id, network),
      documents: documents,
      signer: owner.master.sign,
      peerSource: (count) async => const [],
      initialState: state,
    );

    final created = open(docs, state: await initialState());
    await created.start();
    await created.stop();

    final restarted = open(docs);
    await restarted.start();
    expect(restarted.synced, isTrue);
    expect(restarted.state!.channels.map((c) => c.id), ['general', 'lounge']);
    await restarted.stop();

    final otherDevice = open(SealedDocuments(MemoryBlobStore(), () async => SecretKey(List.filled(32, 9))));
    await otherDevice.start();
    expect(otherDevice.state, isNull);
    expect(otherDevice.synced, isFalse);
    await otherDevice.stop();
  });
}
