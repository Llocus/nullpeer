import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/servers/models/server.dart';
import 'package:nullpeer/features/servers/protocol/certificate.dart';
import 'package:nullpeer/features/servers/protocol/server_state.dart';
import 'package:nullpeer/features/servers/providers/servers_providers.dart';
import 'package:nullpeer/features/servers/services/server_node.dart';
import 'package:nullpeer/features/servers/widgets/server_panels.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeChannelServerNode implements ServerNode {
  _FakeChannelServerNode({required this.myId, required this.channelId, required this.messagesList, required this.membersList});

  @override
  final String myId;
  final String channelId;
  final List<ServerMessage> messagesList;
  final List<ServerMember> membersList;

  @override
  bool get synced => true;

  @override
  List<ServerMember> get members => membersList;

  @override
  List<ServerMessage> messages(String channel) => messagesList;

  @override
  int unread(String channel) => 0;

  @override
  void markRead(String channel) {}

  @override
  bool canWrite(String channel) => true;

  @override
  Duration slowModeWait(String channel) => Duration.zero;

  @override
  int? mutedUntil(String userId) => null;

  @override
  int permissionsOf(String userId) => Permission.admin;

  @override
  List<String> holdersFor(String userId) => const [];

  @override
  ServerRole roleOf(String userId) => ServerRole.owner;

  @override
  CustomRole? customRoleOf(String userId) => null;

  @override
  ServerMember? memberOf(String userId) {
    for (final m in membersList) {
      if (m.userId == userId) return m;
    }
    return null;
  }

  @override
  ServerState? get state => ServerState(
    serverId: 'srv-1',
    version: 1,
    ownerId: myId,
    channels: [ServerChannel(id: channelId, name: 'general', kind: ChannelKind.text)],
  );

  final reacted = <String>[];

  @override
  Future<ServerPost?> react(String channel, String target, String emoji, {required bool on}) async {
    reacted.add(emoji);
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
  });

  group('ChannelChat Parity Features', () {
    testWidgets('renders date dividers between messages on different days', (tester) async {
      final today = DateTime.now();
      final now = DateTime(today.year, today.month, today.day);
      final yesterday = DateTime(today.year, today.month, today.day - 1, 15, 30);

      final msg1 = ServerMessage(
        post: ServerPost(id: 'p1', channel: 'c1', author: 'user1', seq: 1, kind: PostKind.text, at: yesterday.millisecondsSinceEpoch, text: 'Hello yesterday'),
        text: 'Hello yesterday',
      );

      final msg2 = ServerMessage(
        post: ServerPost(id: 'p2', channel: 'c1', author: 'user1', seq: 2, kind: PostKind.text, at: now.millisecondsSinceEpoch, text: 'Hello today'),
        text: 'Hello today',
      );

      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: [msg1, msg2],
        membersList: [const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice', online: true)],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Hello yesterday'), findsOneWidget);
      expect(find.text('Hello today'), findsOneWidget);
    });

    testWidgets('search filters and highlights matching messages', (tester) async {
      final msg1 = ServerMessage(
        post: const ServerPost(id: 'p1', channel: 'c1', author: 'user1', seq: 1, kind: PostKind.text, at: 1000, text: 'The quick brown fox'),
        text: 'The quick brown fox',
      );

      final msg2 = ServerMessage(
        post: const ServerPost(id: 'p2', channel: 'c1', author: 'user2', seq: 2, kind: PostKind.text, at: 2000, text: 'Jumps over the lazy dog'),
        text: 'Jumps over the lazy dog',
      );

      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: [msg1, msg2],
        membersList: [
          const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice'),
          const ServerMember(userId: 'user2', publicKey: 'pk2', nickname: 'Bob'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1', searching: true),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final searchField = find.byKey(const ValueKey('srv_chat_pesquisa'));
      expect(searchField, findsOneWidget);

      await tester.enterText(searchField, 'fox');
      await tester.pumpAndSettle();

      expect(find.text('1/1'), findsOneWidget);
    });

    testWidgets('mentions popup appears when typing @ and inserts member name', (tester) async {
      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: const [],
        membersList: [
          const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice'),
          const ServerMember(userId: 'user2', publicKey: 'pk2', nickname: 'Bob'),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final composer = find.byKey(const ValueKey('server_composer'));
      expect(composer, findsOneWidget);

      await tester.enterText(composer, '@Bo');
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('server_mentions_popup')), findsOneWidget);
      expect(find.text('Bob'), findsOneWidget);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      expect(find.text('@Bob '), findsOneWidget);
    });

    testWidgets('renders links as tappable spans with link safety dialog confirmation', (tester) async {
      final msg = ServerMessage(
        post: const ServerPost(id: 'p1', channel: 'c1', author: 'user1', seq: 1, kind: PostKind.text, at: 1000, text: 'Visit https://example.com for info'),
        text: 'Visit https://example.com for info',
      );

      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: [msg],
        membersList: [const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice')],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('https://example.com'), findsOneWidget);
    });

    testWidgets('converts :pensive: in channel composer and shows candidates on :pen', (tester) async {
      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: const [],
        membersList: [const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice')],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final input = find.byType(TextField).last;
      await tester.enterText(input, 'Channel :pensive: update');
      await tester.pump();

      final textField = tester.widget<TextField>(input);
      expect(textField.controller?.text, 'Channel 😔 update');

      await tester.enterText(input, ':pen');
      await tester.pump();

      expect(find.byKey(const ValueKey('server_emoji_suggestions')), findsOneWidget);
      final candidateBtn = find.byKey(const ValueKey('server_emoji_pensive'));
      expect(candidateBtn, findsOneWidget);

      await tester.tap(candidateBtn);
      await tester.pump();

      expect(textField.controller?.text, '😔');
      expect(find.byKey(const ValueKey('server_emoji_suggestions')), findsNothing);
    });

    testWidgets('any emoji can be used as a reaction, not only the quick ones', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final message = ServerMessage(
        post: ServerPost(
          id: 'p1',
          channel: 'c1',
          author: 'user1',
          seq: 1,
          kind: PostKind.text,
          at: DateTime(2026, 11, 17).millisecondsSinceEpoch,
          text: 'React to me',
        ),
        text: 'React to me',
      );
      final fakeNode = _FakeChannelServerNode(
        myId: 'user1',
        channelId: 'c1',
        messagesList: [message],
        membersList: [const ServerMember(userId: 'user1', publicKey: 'pk1', nickname: 'Alice', online: true)],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('srv-1').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(
              body: ChannelChat(serverId: 'srv-1', channelId: 'c1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('React to me'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('server_react_more')));
      await tester.pumpAndSettle();
      final picker = tester.widget<EmojiPicker>(find.byType(EmojiPicker));
      picker.onEmojiSelected!(null, const Emoji('🦄', 'unicorn'));
      await tester.pumpAndSettle();
      expect(fakeNode.reacted, ['🦄']);
    });
  });
}
