import 'dart:typed_data';

import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/history_archive.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage message(String id, String text, {bool deleted = false, bool viewOnce = false}) =>
    ChatMessage(id: id, text: text, sentAt: 1700000000000, senderId: 'alice', deleted: deleted, viewOnce: viewOnce);

void main() {
  final now = DateTime.utc(2026, 1, 1);
  final conversations = <String, List<ChatMessage>>{
    'bob': [message('m1', 'hello'), message('m2', 'world')],
    'carol': [message('m3', 'hi')],
  };
  final nicknames = {'bob': 'Bobby', 'carol': 'Carol'};

  group('createBackup / openBackup round-trip', () {
    test('round-trips conversations and nicknames', () async {
      final file = await HistoryArchive.createBackup(password: 'secret', userId: 'alice', conversations: conversations, nicknames: nicknames, now: now);
      final contents = await HistoryArchive.openBackup(file, password: 'secret', userId: 'alice');
      expect(contents.conversations['bob']!.length, 2);
      expect(contents.conversations['bob']![0].text, 'hello');
      expect(contents.conversations['carol']![0].text, 'hi');
      expect(contents.nicknames['bob'], 'Bobby');
    });

    test('excludes deleted and view-once messages', () async {
      final file = await HistoryArchive.createBackup(
        password: 'secret',
        userId: 'alice',
        conversations: {
          'bob': [message('m1', 'keep'), message('m2', 'gone', deleted: true), message('m3', 'once', viewOnce: true)],
        },
        nicknames: {},
        now: now,
      );
      final contents = await HistoryArchive.openBackup(file, password: 'secret', userId: 'alice');
      expect(contents.conversations['bob']!.length, 1);
      expect(contents.conversations['bob']![0].text, 'keep');
    });

    test('excludes the local user conversation', () async {
      final file = await HistoryArchive.createBackup(
        password: 'secret',
        userId: 'alice',
        conversations: {
          'alice': [message('m1', 'draft')],
          'bob': [message('m2', 'hi')],
        },
        nicknames: {},
        now: now,
      );
      final contents = await HistoryArchive.openBackup(file, password: 'secret', userId: 'alice');
      expect(contents.conversations.containsKey('alice'), isFalse);
      expect(contents.conversations['bob']!.length, 1);
    });
  });

  group('openBackup error handling', () {
    test('wrong password throws wrongPassword', () async {
      final file = await HistoryArchive.createBackup(password: 'secret', userId: 'alice', conversations: conversations, nicknames: nicknames, now: now);
      expect(
        () => HistoryArchive.openBackup(file, password: 'wrong', userId: 'alice'),
        throwsA(isA<BackupException>().having((e) => e.problem, 'problem', BackupProblem.wrongPassword)),
      );
    });

    test('other account throws otherAccount', () async {
      final file = await HistoryArchive.createBackup(password: 'secret', userId: 'alice', conversations: conversations, nicknames: nicknames, now: now);
      expect(
        () => HistoryArchive.openBackup(file, password: 'secret', userId: 'bob'),
        throwsA(isA<BackupException>().having((e) => e.problem, 'problem', BackupProblem.otherAccount)),
      );
    });

    test('garbage bytes throw notBackup', () async {
      expect(
        () => HistoryArchive.openBackup(Uint8List.fromList([1, 2, 3]), password: 'secret', userId: 'alice'),
        throwsA(isA<BackupException>().having((e) => e.problem, 'problem', BackupProblem.notBackup)),
      );
    });
  });

  group('file naming', () {
    test('backupFileName includes date and account', () {
      final name = HistoryArchive.backupFileName(now);
      expect(name, contains('.npbackup'));
      expect(name, contains('nullpeer_backup'));
    });
  });
}
