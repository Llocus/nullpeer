import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/groups/models/group_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_test.dart' show Directory, TestUser;
import '../support/loopback.dart';

Future<void> pump([int rounds = 5]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;
  late Map<String, Set<String>> allowed;

  Future<ChatService> member(TestUser user) async {
    final transport = PeerTransport(
      userId: user.id,
      relay: hub.join(user.id, user.identity.deviceId),
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      connector: LoopbackConnector(network),
      ice: () async => const IceConfig(),
    );
    final chat = ChatService(
      userId: user.id,
      transport: transport,
      keys: KeyDirectory(directory.client(), ownerId: user.id),
      cipher: MessageCipher(userId: user.id, identity: user.identity),
      history: MemoryChatHistory(),
    )..onGroupMembers = (members) => (allowed[user.id] ??= {}).addAll(members);
    await chat.start();
    return chat;
  }

  late TestUser alice;
  late TestUser bob;
  late TestUser carol;
  late ChatService a;
  late ChatService b;
  late ChatService c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    alice = await TestUser.create('alice');
    bob = await TestUser.create('bob');
    carol = await TestUser.create('carol');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson()
      ..keys['carol'] = await carol.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
    allowed = {};
    a = await member(alice);
    b = await member(bob);
    c = await member(carol);
  });

  test('members exchange messages and reactions and contacts are allowed for each other', () async {
    final group = (await a.createGroup('  Trip   2026 ', ['bob', 'carol']))!;
    expect(group.name, 'Trip 2026');
    await pump();
    expect(b.inGroup(group.id), isTrue);
    expect(c.groups[group.id]?.members, ['alice', 'bob', 'carol']);
    expect(allowed['bob'], {'alice', 'carol'});
    expect(allowed['carol'], {'alice', 'bob'});

    await a.send(group.id, 'hello group');
    await pump();
    expect(b.conversations[group.id]!.single.text, 'hello group');
    expect(c.conversations[group.id]!.single.senderId, 'alice');
    expect(b.unread[group.id], 1);

    await c.send(group.id, 'hi from carol');
    await pump();
    expect(b.conversations[group.id]!.map((message) => message.text), ['hello group', 'hi from carol']);
    expect(a.conversations[group.id]!.last.text, 'hi from carol');

    final first = b.conversations[group.id]!.first;
    await b.react(group.id, first.id, '👍');
    await pump();
    expect(a.conversations[group.id]!.first.reactions['👍'], ['bob']);
    expect(c.conversations[group.id]!.first.reactions['👍'], ['bob']);
    expect(a.conversations['bob'], isNull);
  });

  test('only admins change the group and forged states are rejected', () async {
    final group = (await a.createGroup('Team', ['bob', 'carol']))!;
    await pump();
    expect(await b.updateGroup(group.id, (current) => current.next(name: 'Hijacked')), isNull);

    final forged = await b.createGroup('Other', ['carol']);
    await pump();
    expect(c.groups[forged!.id]?.creator, 'bob');
    expect(c.groups[group.id]!.name, 'Team');

    await a.updateGroup(group.id, (current) => current.next(name: 'Team A', onlyAdminsSend: true));
    await pump();
    expect(b.groups[group.id]!.name, 'Team A');
    await b.send(group.id, 'should not go');
    expect(b.conversations[group.id], isNull);
    await a.send(group.id, 'admins only');
    await pump();
    expect(c.conversations[group.id]!.single.text, 'admins only');
  });

  test('removed members stop receiving and leaving asks an admin to update the group', () async {
    final group = (await a.createGroup('Club', ['bob', 'carol']))!;
    await pump();
    await a.updateGroup(group.id, (current) => current.next(members: ['alice', 'bob']), notify: ['carol']);
    await pump();
    expect(c.inGroup(group.id), isFalse);
    await a.send(group.id, 'after removal');
    await pump();
    expect(b.conversations[group.id]!.single.text, 'after removal');
    expect(c.conversations[group.id], isNull);

    expect(await b.leaveGroup(group.id), isTrue);
    expect(b.inGroup(group.id), isFalse);
    await pump(8);
    expect(a.groups[group.id]!.members, ['alice']);

    expect(await a.leaveGroup(group.id), isFalse);
  });

  test('a restore fills the file of a message that arrived without it and keeps everything else', () async {
    a.restore({
      'bob': [ChatMessage(id: 'm9', text: '📎 trip.mp4', sentAt: 1, senderId: 'bob', status: DeliveryStatus.read)],
    }, const {});
    final file = Attachment(blobId: 'b' * 32, key: 'k', digest: 'd' * 64, name: 'trip.mp4', mime: 'video/mp4', size: 4, kind: AttachmentKind.file);
    final (_, restored, skipped) = a.restore({
      'bob': [
        ChatMessage(id: 'm9', text: '', sentAt: 1, senderId: 'bob', status: DeliveryStatus.read, attachment: file),
        ChatMessage(id: 'm9', text: 'other', sentAt: 1, senderId: 'bob', status: DeliveryStatus.read),
      ],
    }, const {});
    final message = a.conversations['bob']!.single;
    expect((message.text, message.attachment?.name, restored, skipped), ('', 'trip.mp4', 0, 1));
  });

  test('group state json rejects malformed groups', () {
    expect(GroupState.fromJson({'id': 'nope'}), isNull);
    final valid = GroupState(id: ChatService.newGroupId(), name: 'x', creator: 'a', members: ['a', 'b'], admins: ['a'], version: 1);
    expect(GroupState.fromJson(valid.toJson())?.members, ['a', 'b']);
    expect(GroupState.rejection(current: null, next: valid, signatureValid: false), 'signature');
    expect(
      GroupState.rejection(
        current: valid,
        next: valid.next(admins: ['b']).signedBy('b', 'd', 's'),
        signatureValid: true,
      ),
      'not_admin',
    );
    expect(
      GroupState.rejection(
        current: valid,
        next: valid.next(members: ['b'], admins: ['b']).signedBy('a', 'd', 's'),
        signatureValid: true,
      ),
      isNull,
    );
  });
}
