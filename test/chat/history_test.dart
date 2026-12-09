import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/history_archive.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_test.dart' show Directory, FakeTransport, TestUser;

ChatMessage message(
  String id,
  String sender,
  String text,
  int at, {
  bool viewOnce = false,
  bool deleted = false,
  MessageContent? content,
  Map<String, List<String>> reactions = const {},
}) => ChatMessage(
  id: id,
  text: text,
  sentAt: at,
  senderId: sender,
  viewOnce: viewOnce,
  deleted: deleted,
  content: content,
  reactions: reactions,
  status: DeliveryStatus.delivered,
);

void main() {
  final now = DateTime(2026, 3, 4, 5, 6);
  final chat = ConversationExport(
    peerId: 'bob',
    title: 'Bob / Work',
    messages: [
      message(
        '2',
        'bob',
        'second\nline',
        DateTime(2026, 1, 2, 10, 30).millisecondsSinceEpoch,
        reactions: {
          '👍': ['alice', 'carol'],
        },
      ),
      message('1', 'alice', 'first', DateTime(2026, 1, 2, 10, 0).millisecondsSinceEpoch),
      message('3', 'bob', 'secret', DateTime(2026, 1, 2, 11, 0).millisecondsSinceEpoch, viewOnce: true),
      message(
        '4',
        'alice',
        '',
        DateTime(2026, 1, 2, 12, 0).millisecondsSinceEpoch,
        content: const PollContent(question: 'Lunch?', options: ['Yes', 'No'], multiple: false),
      ),
    ],
  );
  String nameOf(String id) => id == 'bob' ? 'Bob' : id;

  test('text export is ordered, names authors and hides one-time content', () {
    final text = HistoryArchive.toText(chat, userId: 'alice', myName: 'Alice', nameOf: nameOf, now: now);
    final lines = text.split('\n');
    expect(lines.first, contains('Bob / Work'));
    final first = lines.indexWhere((line) => line.contains('Alice: first'));
    final second = lines.indexWhere((line) => line.contains('Bob: second'));
    expect(first, greaterThan(0));
    expect(second, greaterThan(first));
    expect(lines[second + 1], startsWith('    line'));
    expect(text, contains('👍×2'));
    expect(text, isNot(contains('secret')));
    expect(text, contains('Lunch? — Yes | No'));
    expect(HistoryArchive.conversationFileName('Bob / Work', now, json: false), 'nullpeer_Bob_Work_20260304.txt');
  });

  test('json and zip exports contain every chat without one-time content', () {
    final json = jsonDecode(utf8.decode(HistoryArchive.conversationFile(chat, json: true, userId: 'alice', myName: 'Alice', nameOf: nameOf, now: now))) as Map;
    expect((json['messages'] as List).map((item) => (item as Map)['id']), ['1', '2', '3', '4']);
    expect(jsonEncode(json), isNot(contains('secret')));
    final zip = ZipDecoder().decodeBytes(
      HistoryArchive.allChatsZip(
        [
          chat,
          ConversationExport(peerId: 'x', title: 'Bob / Work', messages: [message('9', 'x', 'hi', 1)]),
        ],
        userId: 'alice',
        myName: 'Alice',
        nameOf: nameOf,
        now: now,
      ),
    );
    expect(zip.files.map((file) => file.name), containsAll(['chats/Bob_Work.txt', 'chats/Bob_Work_2.txt', 'all_chats.json']));
  });

  group('encrypted backup', () {
    test('round trips only for the right password and account and rejects tampering', () async {
      final backup = await HistoryArchive.createBackup(
        password: 'correct horse',
        userId: 'alice',
        conversations: {'bob': chat.messages},
        nicknames: {'bob': 'Boss'},
        now: now,
      );
      expect(utf8.decode(backup, allowMalformed: true), isNot(contains('second')));
      final opened = await HistoryArchive.openBackup(backup, password: 'correct horse', userId: 'alice');
      expect(opened.conversations['bob']!.map((item) => item.id), unorderedEquals(['1', '2', '4']));
      expect(opened.nicknames, {'bob': 'Boss'});

      Future<BackupProblem?> problem(Uint8List file, {String password = 'correct horse', String user = 'alice'}) async {
        try {
          await HistoryArchive.openBackup(file, password: password, userId: user);
          return null;
        } on BackupException catch (error) {
          return error.problem;
        }
      }

      expect(await problem(backup, password: 'wrong horse'), BackupProblem.wrongPassword);
      expect(await problem(backup, user: 'mallory'), BackupProblem.otherAccount);
      final tampered = Uint8List.fromList(backup)..[backup.length - 1] ^= 1;
      expect(await problem(tampered), BackupProblem.wrongPassword);
      expect(await problem(Uint8List.fromList(utf8.encode('hello world, not a backup at all'))), BackupProblem.notBackup);
      final newer = Uint8List.fromList(backup)..[4] = 0x39;
      expect(await problem(newer), BackupProblem.newerVersion);
    });

    test('old messages are pruned except those with media kept forever, and recent sends are protected', () async {
      SharedPreferences.setMockInitialValues({});
      final alice = await TestUser.create('alice');
      final directory = Directory()..keys['alice'] = await alice.keysJson();
      final service = ChatService(
        userId: 'alice',
        transport: FakeTransport(),
        keys: KeyDirectory(directory.client(), ownerId: 'alice'),
        cipher: MessageCipher(userId: 'alice', identity: alice.identity),
        history: MemoryChatHistory(),
      );
      await service.start();
      Attachment file(String seed) => Attachment(
        blobId: seed * 32,
        key: base64Encode(List.filled(32, 1)),
        digest: seed * 64,
        name: 'f.jpg',
        mime: 'image/jpeg',
        size: 1,
        kind: AttachmentKind.image,
      );
      final old = DateTime(2025, 1, 1).millisecondsSinceEpoch;
      final recent = DateTime(2026, 6, 1).millisecondsSinceEpoch;
      service.restore({
        'bob': [
          ChatMessage(id: 'a', text: 'old text', sentAt: old, senderId: 'bob'),
          ChatMessage(id: 'b', text: '', sentAt: old, senderId: 'bob', attachment: file('b')),
          ChatMessage(id: 'c', text: '', sentAt: old, senderId: 'bob', attachment: file('c')),
          ChatMessage(id: 'd', text: 'new', sentAt: recent, senderId: 'alice', attachment: file('d')),
        ],
        'carol': [ChatMessage(id: 'e', text: 'ancient', sentAt: old, senderId: 'carol')],
      }, const {});
      final removed = service.pruneMessages(DateTime(2026, 1, 1), keep: {'c' * 32});
      expect(removed.map((attachment) => attachment.blobId), ['b' * 32]);
      expect(service.conversations['bob']!.map((message) => message.id), ['c', 'd']);
      expect(service.conversations['carol'], isNull);
      expect(service.protectedBlobs(DateTime(2026, 5, 25)), {'d' * 32});
      expect(service.protectedBlobs(DateTime(2026, 7, 1)), isEmpty);
    });

    test('restoring merges without duplicates, resends or unread noise', () async {
      SharedPreferences.setMockInitialValues({});
      final alice = await TestUser.create('alice');
      final directory = Directory()..keys['alice'] = await alice.keysJson();
      final transport = FakeTransport();
      final service = ChatService(
        userId: 'alice',
        transport: transport,
        keys: KeyDirectory(directory.client(), ownerId: 'alice'),
        cipher: MessageCipher(userId: 'alice', identity: alice.identity),
        history: MemoryChatHistory(),
      );
      await service.start();
      final (chats, restored, skipped) = service.restore(
        {
          'bob': [chat.messages[0], chat.messages[1], chat.messages[2], chat.messages[0]],
          'alice': [message('self', 'alice', 'x', 1)],
        },
        {'bob': 'Boss'},
      );
      expect((chats, restored, skipped), (1, 2, 3));
      expect(service.conversations['bob']!.map((item) => item.id), ['1', '2']);
      expect(service.unread, isEmpty);
      expect(service.nicknames['bob'], 'Boss');
      expect(transport.sent.where((event) => event.type == 'message'), isEmpty);
      expect(
        service.restore({
          'bob': [chat.messages[0]],
        }, const {}).$2,
        0,
      );
    });
  });
}
