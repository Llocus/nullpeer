import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/crypto/aead.dart';
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/saved_notes/notes_sync.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:nullpeer/features/saved_notes/saved_notes_store.dart';

import '../widgets/app_test.dart' show FakeAuth, session;

Future<Map<String, Object?>> sealed(String master, String text, {Attachment? attachment, MessageContent? content}) async {
  final key = await Hkdf(
    hmac: Hmac.sha256(),
    outputLength: 32,
  ).deriveKey(secretKey: SecretKey(base64Decode(master)), nonce: utf8.encode('nullpeer-saved-notes-v1'));
  return {
    'ciphertext': await Aead.sealText(key, text),
    if (attachment != null || content != null) 'content': await Aead.sealText(key, jsonEncode({'a': attachment?.toJson(), 'c': content?.toJson()})),
  };
}

ChatMessage note(String id, {int at = 1, String text = 'note'}) => ChatMessage(id: id, text: text, sentAt: at, senderId: 'me');

final photo = Attachment(
  blobId: 'a' * 32,
  key: base64Encode(List.filled(32, 7)),
  digest: 'b' * 64,
  name: 'beach.jpg',
  mime: 'image/jpeg',
  size: 2048,
  kind: AttachmentKind.image,
);

void main() {
  test('notes left on the server open with their attachments and content', () async {
    final master = base64Encode(List.filled(32, 3));
    final payloads = [
      await sealed(master, 'only text'),
      await sealed(master, 'the beach', attachment: photo),
      await sealed(master, '', content: const LocationContent(latitude: -23.5, longitude: -46.6, label: 'Casa')),
    ];
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode([
          for (final (index, payload) in payloads.indexed) {'id': 'n$index', 'payload': payload, 'created_at': index},
        ]),
        200,
      ),
    );
    final notes = await SavedNotesService(ApiClient('http://notes.test', client: client), master).list('me');
    expect(notes.map((note) => note.text), ['only text', 'the beach', '']);
    expect(notes[0].attachment, isNull);
    expect(notes[1].attachment, photo);
    expect((notes[2].content as LocationContent).label, 'Casa');
  });

  group('local store', () {
    test('a deleted note stays deleted when an old copy arrives later', () async {
      final store = SavedNotesStore(MemoryJsonStore());
      await store.add(note('a'));
      await store.remove('a');
      await store.merge(notes: [note('a')]);
      expect(await store.all(), isEmpty);
      expect((await store.versions())['a']!.removed, isTrue);
    });

    test('notes survive a restart and invalid ids are refused', () async {
      final backing = MemoryJsonStore();
      final store = SavedNotesStore(backing);
      await store.add(note('a', at: 2));
      await store.add(note('b', at: 1));
      await store.add(note('../bad'));
      final reopened = SavedNotesStore(backing);
      expect((await reopened.all()).map((note) => note.id), ['b', 'a']);
    });
  });

  group('sync between own devices', () {
    late SavedNotesStore phone;
    late SavedNotesStore laptop;
    late NotesSync phoneSync;
    late NotesSync laptopSync;
    final frames = <String>[];

    setUp(() {
      frames.clear();
      phone = SavedNotesStore(MemoryJsonStore());
      laptop = SavedNotesStore(MemoryJsonStore());
      phoneSync = NotesSync(
        userId: 'me',
        store: phone,
        send: (type, body) async {
          frames.add(type);
          await laptopSync.onFrame('me', type, jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
          return true;
        },
      );
      laptopSync = NotesSync(
        userId: 'me',
        store: laptop,
        send: (type, body) async {
          frames.add(type);
          await phoneSync.onFrame('me', type, jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
          return true;
        },
      );
    });

    test('a note written while apart arrives when the devices meet', () async {
      await phone.add(note('a', text: 'from the phone'));
      await laptop.add(note('b', text: 'from the laptop'));
      await phoneSync.announce();
      await laptopSync.announce();
      expect((await laptop.all()).map((note) => note.text), containsAll(['from the phone', 'from the laptop']));
      expect((await phone.all()).map((note) => note.text), containsAll(['from the phone', 'from the laptop']));
    });

    test('new notes and deletions travel right away', () async {
      final added = note('a', text: 'milk');
      await phone.add(added);
      await phoneSync.added(added);
      expect((await laptop.all()).single.text, 'milk');
      final at = await laptop.remove('a');
      await laptopSync.removed('a', at!);
      expect(await phone.all(), isEmpty);
    });

    test('a deletion made while apart wins over the other device copy', () async {
      final added = note('a');
      await phone.add(added);
      await phoneSync.added(added);
      await laptop.remove('a');
      await laptopSync.announce();
      await phoneSync.announce();
      expect(await phone.all(), isEmpty);
      expect(await laptop.all(), isEmpty);
    });

    test('frames from other people are ignored', () async {
      await laptopSync.onFrame('stranger', NotesSync.itemsFrame, {
        'items': [note('x').toJson()],
      });
      expect(await laptop.all(), isEmpty);
    });
  });

  group('moving notes off the server', () {
    ProviderContainer container(http.Client client) {
      final created = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(ApiClient('http://notes.test', client: client)),
          authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
          savedNotesStoreProvider.overrideWithValue(MemoryJsonStore()),
        ],
      );
      addTearDown(created.dispose);
      return created;
    }

    test('server notes are copied to the device once and then erased from the server', () async {
      final payload = await sealed(session.masterPrivateKey, '', attachment: photo);
      final requests = <String>[];
      final notes = container(
        MockClient((request) async {
          requests.add(request.method);
          if (request.method == 'DELETE') return http.Response('{}', 200);
          return http.Response(
            jsonEncode([
              {'id': 'n1', 'payload': payload, 'created_at': 1},
            ]),
            200,
          );
        }),
      ).read(savedNotesProvider.notifier);
      expect(await notes.referencedBlobs(), {'a' * 32});
      expect(requests, ['GET', 'DELETE']);
      await notes.load();
      expect(requests, ['GET', 'DELETE']);
    });

    test('while the server copy cannot be read the cleanup gets nothing to go on', () async {
      final notes = container(MockClient((request) async => http.Response('{"error_code":"ERR_INTERNAL"}', 500))).read(savedNotesProvider.notifier);
      expect(await notes.referencedBlobs(), isNull);
    });

    test('new notes are never sent to the server', () async {
      final requests = <String>[];
      final notes = container(
        MockClient((request) async {
          requests.add(request.method);
          return http.Response(request.method == 'GET' ? '[]' : '{}', 200);
        }),
      ).read(savedNotesProvider.notifier);
      await notes.load();
      await notes.add('local only');
      await notes.delete((await notes.store!.all()).single.id);
      expect(requests, ['GET', 'DELETE']);
    });
  });
}
