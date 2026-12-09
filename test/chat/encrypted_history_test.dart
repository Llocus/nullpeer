import 'dart:io';

import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory folder;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    folder = await Directory.systemTemp.createTemp('history');
  });

  tearDown(() => folder.delete(recursive: true));

  ChatSnapshot snapshot(String text) => ChatSnapshot(
    conversations: {
      'bob': [ChatMessage(id: '1', text: text, sentAt: 1, senderId: 'bob')],
    },
  );

  test('the history lives in its own encrypted file and the last save wins', () async {
    final history = EncryptedChatHistory('me', folder: () async => folder);
    final first = history.save(snapshot('first'));
    final second = history.save(snapshot('second'));
    await Future.wait([first, second]);
    final file = File('${folder.path}/me.bin');
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), isNot(contains('second')));
    expect((await SharedPreferences.getInstance()).getKeys(), isNot(contains('nullpeer.history.me')));
    expect((await EncryptedChatHistory('me', folder: () async => folder).load()).conversations['bob']!.single.text, 'second');
  });

  test('a history kept in the preferences moves to its file on the first load', () async {
    await EncryptedChatHistory('me', folder: () async => null).save(snapshot('from before'));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.containsKey('nullpeer.history.me'), isTrue);
    final loaded = await EncryptedChatHistory('me', folder: () async => folder).load();
    expect(loaded.conversations['bob']!.single.text, 'from before');
    expect(preferences.containsKey('nullpeer.history.me'), isFalse);
    expect(File('${folder.path}/me.bin').existsSync(), isTrue);
    expect((await EncryptedChatHistory('me', folder: () async => folder).load()).conversations['bob']!.single.text, 'from before');
  });

  test('a damaged file reads as an empty history', () async {
    File('${folder.path}/me.bin').writeAsStringSync('not sealed');
    expect((await EncryptedChatHistory('me', folder: () async => folder).load()).conversations, isEmpty);
  });
}
