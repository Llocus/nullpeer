import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/features/stories/models/story.dart';
import 'package:nullpeer/features/stories/services/story_service.dart';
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
  final friendships = <String, Set<String>>{
    'alice': {'bob', 'carol'},
    'bob': {'alice'},
    'carol': {'alice'},
  };

  final closers = <StoryService, Future<void> Function()>{};

  Future<StoryService> member(TestUser user, {JsonStore? store}) async {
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
    final stories = StoryService(
      userId: user.id,
      chat: chat,
      store: store ?? MemoryJsonStore(),
      isFriend: (id) => friendships[user.id]!.contains(id),
      friends: () => friendships[user.id]!,
    );
    await chat.start();
    await stories.start();
    closers[stories] = () async {
      await stories.dispose();
      await chat.dispose();
      await transport.dispose();
    };
    return stories;
  }

  late StoryService a;
  late StoryService b;
  late StoryService c;
  late TestUser aliceUser;
  late MemoryJsonStore aliceStore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final alice = aliceUser = await TestUser.create('alice');
    final bob = await TestUser.create('bob');
    final carol = await TestUser.create('carol');
    directory = Directory()
      ..keys['alice'] = await alice.keysJson()
      ..keys['bob'] = await bob.keysJson()
      ..keys['carol'] = await carol.keysJson();
    hub = RelayHub();
    network = LoopbackNetwork();
    aliceStore = MemoryJsonStore();
    a = await member(alice, store: aliceStore);
    b = await member(bob);
    c = await member(carol);
  });

  Story draft(String text) => Story(id: Story.newId(), author: 'alice', kind: StoryKind.text, createdAt: DateTime.now().millisecondsSinceEpoch, text: text);

  test('friends receive, view and like a story and the author sees who did', () async {
    final story = (await a.publish(draft('hello world')))!;
    await pump();
    expect(b.others['alice']?.single.text, 'hello world');
    expect(b.unseen('alice'), isTrue);
    expect(c.others['alice'], isNotNull);

    final received = b.others['alice']!.single;
    await b.view(received);
    await b.like(received, true);
    await pump();
    expect(b.unseen('alice'), isFalse);
    expect(a.mine.single.viewers.keys, ['bob']);
    expect(a.mine.single.likes, 1);

    await a.delete(story.id);
    await pump();
    expect(b.others['alice'], isNull);
    expect(c.others['alice'], isNull);
  });

  test('privacy picks the audience and outsiders are ignored', () async {
    a.setPrivacy(const StoryPrivacy(audience: StoryAudience.except, people: {'carol'}));
    await a.publish(draft('not for carol'));
    await pump();
    expect(b.others['alice'], isNotNull);
    expect(c.others['alice'], isNull);

    await c.chat.post('bob', 'story_post', {
      'story': Story(id: Story.newId(), author: 'carol', kind: StoryKind.text, createdAt: DateTime.now().millisecondsSinceEpoch, text: 'spam').toWire(),
    });
    await pump();
    expect(b.others['carol'], isNull);
  });

  test('stories expire after a day', () async {
    await a.publish(draft('short lived'));
    await pump();
    final later = DateTime.now().add(const Duration(hours: 25));
    a.now = () => later;
    b.now = () => later;
    expect(await a.expire(), 1);
    expect(await b.expire(), 1);
    expect(a.mine, isEmpty);
    expect(b.others, isEmpty);
  });

  test('story json rejects malformed stories', () {
    final now = DateTime.now();
    final valid = draft('ok').toWire();
    expect(Story.fromJson(valid, now: now), isNotNull);
    expect(Story.fromJson({...valid, 'id': 'nope'}, now: now), isNull);
    expect(Story.fromJson({...valid, 'text': ''}, now: now), isNull);
    expect(Story.fromJson({...valid, 'kind': 'image'}, now: now), isNull);
    expect(Story.fromJson({...valid, 'font_size': 400}, now: now), isNull);
    expect(Story.fromJson({...valid, 'created_at': now.add(const Duration(hours: 1)).millisecondsSinceEpoch}, now: now), isNull);
  });

  test('newly added device syncs own stories on startup', () async {
    await a.publish(draft('story on first device'));
    expect(a.mine.single.text, 'story on first device');

    final alice2 = await aliceUser.addDevice('alice_phone');
    directory.keys['alice'] = await alice2.keysJson();
    final a2 = await member(alice2);
    await pump();

    expect(a2.mine, hasLength(1));
    expect(a2.mine.single.text, 'story on first device');
  });

  test('a story deleted while another device was off does not come back', () async {
    final story = await a.publish(draft('delete me'));
    final aliceLaptop = await aliceUser.addDevice('alice_laptop');
    directory.keys['alice'] = await aliceLaptop.keysJson();
    final laptopStore = MemoryJsonStore();
    var laptop = await member(aliceLaptop, store: laptopStore);
    await pump();
    expect(laptop.mine.single.id, story!.id);

    await closers[laptop]!();
    await pump();
    await a.delete(story.id);
    await pump();
    expect(a.mine, isEmpty);
    await closers[a]!();
    await pump();

    laptop = await member(aliceLaptop, store: laptopStore);
    a = await member(aliceUser, store: aliceStore);
    await pump();
    await pump();
    await laptop.requestSync();
    await pump();
    await pump();
    expect(a.mine, isEmpty);
    expect(laptop.mine, isEmpty);
  });
}
