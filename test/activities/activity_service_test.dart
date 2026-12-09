import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/features/activities/games/activity_rules.dart';
import 'package:nullpeer/features/activities/services/activity_service.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/chat_test.dart' show Directory, TestUser;
import '../support/loopback.dart';

Future<void> pump([int rounds = 6]) async {
  for (var round = 0; round < rounds; round++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void main() {
  late Directory directory;
  late RelayHub hub;
  late LoopbackNetwork network;
  late ActivityService a;
  late ActivityService b;
  late ActivityService c;

  Future<ActivityService> member(TestUser user) async {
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
    );
    final activities = ActivityService(userId: user.id, chat: chat, store: MemoryJsonStore());
    await chat.start();
    await activities.start();
    transport.peerReady.listen((user) => activities.peerReady(user));
    return activities;
  }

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
    a = await member(alice);
    b = await member(bob);
    c = await member(carol);
  });

  test('a friend joins a chess game from the chat invite and the host validates every move', () async {
    final session = (await a.create('bob', ActivityType.chess))!;
    await pump();
    final invite = b.chat.conversations['alice']!.single.content;
    expect(invite, isA<ActivityContent>());
    await b.join(invite! as ActivityContent, host: 'alice', conversation: 'alice');
    await pump();
    expect(b.session(session.id)?.status, ActivityStatus.active);
    expect(a.session(session.id)?.players, containsAll(['alice', 'bob']));

    expect(await b.act(session.id, {'t': 'play', 'move': 'e2e4'}), isTrue);
    await pump();
    expect(a.session(session.id)!.rev, 0);

    expect(await a.act(session.id, {'t': 'play', 'move': 'e2e4'}), isTrue);
    await pump();
    expect((b.session(session.id)!.state!['moves'] as List), ['e2e4']);
    await b.act(session.id, {'t': 'play', 'move': 'e7e5'});
    await pump();
    expect(a.session(session.id)!.state!['black'], 'bob');
    expect(b.session(session.id)!.rev, 2);
  });

  test('outsiders cannot join or move and forged state from a non-host is ignored', () async {
    final session = (await a.create('bob', ActivityType.ticTacToe))!;
    await pump();
    await c.join(
      ActivityContent(id: session.id, kind: 'ticTacToe'),
      host: 'alice',
      conversation: 'alice',
    );
    await pump();
    expect(a.session(session.id)!.players, isNot(contains('carol')));
    expect(c.session(session.id)!.state, isNull);

    await b.join(
      ActivityContent(id: session.id, kind: 'ticTacToe'),
      host: 'alice',
      conversation: 'alice',
    );
    await pump();
    await c.chat.sendLive('bob', 'activity', {
      'k': 'state',
      'id': session.id,
      'type': 'ticTacToe',
      'rev': 99,
      'state': {...initialState(ActivityType.ticTacToe, 'carol')!},
    });
    await pump();
    expect(b.session(session.id)!.rev, 0);
    expect(b.session(session.id)!.state!['white'], 'alice');
  });

  test('word game players share only the colour pattern', () async {
    final session = (await a.create('bob', ActivityType.word, language: 'en'))!;
    await pump();
    await b.join(
      ActivityContent(id: session.id, kind: 'word', language: 'en'),
      host: 'alice',
      conversation: 'alice',
    );
    await pump();
    final answer = ActivityService.answerOf(b.session(session.id)!)!;
    expect(await b.guess(session.id, answer), isTrue);
    await pump();
    final players = a.session(session.id)!.state!['players'] as Map;
    expect(players['bob'], {
      'patterns': ['22222'],
      'done': 'won',
    });
    expect(a.session(session.id)!.state.toString(), isNot(contains(answer)));
  });

  test('the host ending a game ends it for everyone', () async {
    final session = (await a.create('bob', ActivityType.checkers))!;
    await pump();
    await b.join(
      ActivityContent(id: session.id, kind: 'checkers'),
      host: 'alice',
      conversation: 'alice',
    );
    await pump();
    await a.leave(session.id);
    await pump();
    expect(b.session(session.id)!.status, ActivityStatus.ended);
  });

  test('joining a game the host no longer has ends it instead of waiting forever', () async {
    const gone = 'act_0123456789abcdef01234567';
    await b.join(
      const ActivityContent(id: gone, kind: 'chess'),
      host: 'alice',
      conversation: 'alice',
    );
    expect(b.session(gone)!.status, ActivityStatus.joining);
    await pump();
    expect(b.session(gone)!.status, ActivityStatus.ended);
  });

  test('server channel games only let in members the server vouches for', () async {
    const conversation = 'srv:abc:general';
    bool members(String room, String user) => room == conversation && (user == 'alice' || user == 'bob');
    expect(await a.open(conversation, ActivityType.ticTacToe), isNull);
    for (final service in [a, b, c]) {
      service.externalMember = members;
    }
    expect(await a.create(conversation, ActivityType.ticTacToe), isNull);
    final session = (await a.open(conversation, ActivityType.ticTacToe))!;
    final card = ActivityContent(id: session.id, kind: 'ticTacToe');
    await b.join(card, host: 'alice', conversation: conversation);
    await c.join(card, host: 'alice', conversation: conversation);
    await pump();
    expect(a.session(session.id)!.players, {'alice', 'bob'});
    expect(b.session(session.id)!.status, ActivityStatus.active);
    expect(c.session(session.id)!.state, isNull);
    expect(await b.act(session.id, {'t': 'play', 'cell': 4}), isTrue);
  });
}
