@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/config/app_config.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/realtime/realtime_client.dart';
import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/core/crypto/kdf.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/media_vault.dart';
import 'package:nullpeer/features/auth/services/auth_service.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/services/blob_exchange.dart';
import 'package:nullpeer/features/chat/services/chat_history.dart';
import 'package:nullpeer/features/chat/services/chat_service.dart';
import 'package:nullpeer/features/chat/services/friends_service.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/profile/profile.dart';
import 'package:nullpeer/features/profile/profile_service.dart';
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/features/saved_notes/notes_sync.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:nullpeer/features/saved_notes/saved_notes_store.dart';
import 'package:nullpeer/core/crypto/master_key.dart';
import 'package:nullpeer/features/servers/services/servers_api.dart';
import 'package:nullpeer/features/update/update_models.dart';
import 'package:nullpeer/features/update/update_platform.dart';
import 'package:nullpeer/features/update/update_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/loopback.dart';

final server = Platform.environment['NULLPEER_SERVER'] ?? 'http://127.0.0.1:8080';

class SecondDeviceStorage extends FlutterSecureStorage {
  final values = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values.remove(key);
}

class Account {
  Account(this.api, this.store, this.auth);

  final ApiClient api;
  final SessionStore store;
  final AuthService auth;
  late Session session;

  static Account create({FlutterSecureStorage? storage}) {
    final api = ApiClient(server);
    final store = SessionStore(storage: storage);
    return Account(api, store, AuthService(api, store));
  }
}

class Collecting implements UpdatePlatform {
  Collecting(this.build);

  final int build;
  int bytes = 0;

  @override
  bool get canDownload => true;

  @override
  Future<InstalledVersion> installed() async => InstalledVersion(platform: 'linux', version: '9.0.0', build: build, patch: 0, arch: 'x86_64');

  @override
  Future<int> stored(UpdateOffer offer) async => 0;

  @override
  Future<void> install(UpdateOffer offer, Stream<List<int>> bytes, ProgressCallback onProgress, {int offset = 0}) async {
    await for (final chunk in bytes) {
      this.bytes += chunk.length;
    }
  }

  @override
  Future<InstallMode> installMode(UpdateOffer offer) async => InstallMode.immediate;

  @override
  Future<void> finishInstall() async {}

  @override
  Future<void> markHealthy() async {}

  @override
  Future<bool> isRejected(Release release) async => false;

  @override
  Future<void> restart({bool hidden = false}) async {}
}

Future<T> eventually<T>(T? Function() probe, [String label = 'condition']) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    final value = probe();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException('$label not met');
}

Future<void> until(Future<bool> Function() check, String label) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (await check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException('$label not met');
}

final network = LoopbackNetwork();

class Node {
  Node(this.chat, this.client, this.transport, this.media, this.exchange);

  final ChatService chat;
  final RealtimeClient client;
  final PeerTransport transport;
  final MediaService media;
  final BlobExchange exchange;

  Future<void> dispose() async {
    await exchange.dispose();
    await chat.dispose();
    await transport.dispose();
    await client.dispose();
  }
}

Future<Node> connect(Account account, {void Function(ChatService chat, PeerTransport transport)? before}) async {
  final identity = await account.store.identityFor(account.session);
  final client = RealtimeClient(
    uri: AppConfig(baseUrl: server, releasePublicKey: '').webSocketUri,
    token: () => account.session.token,
    deviceId: identity.deviceId,
  );
  final keys = KeyDirectory(account.api, ownerId: account.session.userId);
  final cipher = MessageCipher(userId: account.session.userId, identity: identity);
  final transport = PeerTransport(
    userId: account.session.userId,
    relay: client,
    keys: keys,
    cipher: cipher,
    connector: LoopbackConnector(network),
    ice: () async => IceConfig.fromJson(await account.api.getJson('/api/auth/turn-credentials')),
  );
  final store = MediaVault(MemoryBlobStore(), () async => SecretKey(Kdf.randomBytes(32)));
  final exchange = BlobExchange(transport, store);
  final chat = ChatService(userId: account.session.userId, transport: transport, keys: keys, cipher: cipher, history: MemoryChatHistory());
  await chat.start();
  before?.call(chat, transport);
  await client.connect();
  await eventually(() => client.isConnected ? true : null);
  return Node(chat, client, transport, MediaService(store)..attach(exchange), exchange);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final health = await HttpClient().getUrl(Uri.parse('$server/health')).then((request) => request.close());
    expect(health.statusCode, 200, reason: 'start the backend with backend/start.sh');
  });

  test('full user journey against the running microservices', () async {
    final alice = Account.create();
    final bob = Account.create();
    final registered = await alice.auth.register('Alice', 'alice password 1');
    alice.session = registered.session;
    bob.session = (await bob.auth.register('Bob', 'bob password 1')).session;
    expect(alice.session.handle, startsWith('alice#'));
    expect(registered.recoveryCode, isNotEmpty);

    await expectLater(
      alice.auth.login(alice.session.loginId, 'wrong password'),
      throwsA(isA<ApiException>().having((e) => e.errorCode, 'code', 'ERR_INVALID_CREDENTIALS')),
    );
    alice.session = await alice.auth.login(alice.session.loginId.toLowerCase(), 'alice password 1');

    final uniqueName = 'bob${DateTime.now().millisecondsSinceEpoch % 100000}';
    expect(await bob.auth.checkUniqueName(uniqueName), isNull);
    expect(await bob.auth.setUniqueName(uniqueName), uniqueName);

    final aliceFriends = FriendsService(alice.api);
    final bobFriends = FriendsService(bob.api);
    final aliceNode = await connect(alice);
    final bobNode = await connect(bob);
    final aliceChat = aliceNode.chat;
    final bobChat = bobNode.chat;
    final request = await aliceFriends.request('@$uniqueName');
    expect(request.connected, isFalse);
    expect(request.userId, bob.session.userId);
    await aliceFriends.setRequestNote(request.userId, await aliceChat.sealRequestNote(request.userId, 'hi bob'));
    final pending = await bobFriends.list();
    expect(pending.single.incoming, isTrue);
    expect(pending.single.note, isNot(contains('hi bob')));
    expect(await bobChat.openRequestNote(alice.session.userId, pending.single.note), 'hi bob');
    expect(await aliceChat.openRequestNote(alice.session.userId, pending.single.note), isNull);
    await bobFriends.accept(alice.session.userId);
    expect((await aliceFriends.list()).single.accepted, isTrue);

    final aliceProfiles = ProfileService(alice.api, alice.session.masterPrivateKey);
    const profile = Profile(displayName: 'Alice A', note: 'on a trip', updatedAt: 1);
    expect((await aliceProfiles.load()).displayName, isEmpty);
    await aliceProfiles.clear();
    await eventually(() => aliceNode.transport.openDevices(bob.session.userId).isNotEmpty ? true : null, 'direct link');
    await aliceChat.shareProfile(profile, [bob.session.userId]);
    await eventually(() => bobChat.profiles[alice.session.userId]?.displayName == 'Alice A' ? true : null, 'profile');
    await aliceChat.send(bob.session.userId, 'end to end hello');
    final received = await eventually(() => bobChat.conversations[alice.session.userId]?.firstOrNull, 'message');
    expect(received.text, 'end to end hello');
    await eventually(() => aliceChat.conversations[bob.session.userId]?.single.status == DeliveryStatus.delivered ? true : null);
    bobChat.openConversation(alice.session.userId);
    await eventually(() => aliceChat.conversations[bob.session.userId]?.single.status == DeliveryStatus.read ? true : null, 'read receipt');
    await eventually(() => aliceChat.presence[bob.session.userId]?.isReachable == true ? true : null);

    final document = await PreparedFile.prepare(Uint8List.fromList(utf8.encode('quarterly numbers')), 'report.txt');
    final attachment = await aliceNode.media.upload(document);
    await aliceChat.send(bob.session.userId, 'see attached', attachment: attachment);
    final withFile = await eventually(() => bobChat.conversations[alice.session.userId]?.where((m) => m.attachment != null).firstOrNull, 'attachment');
    expect(utf8.decode(await bobNode.media.download(withFile.attachment!, holders: [alice.session.userId])), 'quarterly numbers');
    final outsider = Account.create();
    outsider.session = (await outsider.auth.register('Mallory', 'mallory password 1')).session;
    final outsiderNode = await connect(outsider);
    expect(outsiderNode.transport.send('message', targetId: alice.session.userId, payload: const {}), isFalse);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(outsiderNode.transport.openDevices(alice.session.userId), isEmpty);
    await outsiderNode.dispose();

    final notes = SavedNotesService(bob.api, bob.session.masterPrivateKey);
    expect(await notes.list(bob.session.userId), isEmpty);
    await notes.clear();

    final servers = ServersApi(alice.api);
    final serverId = await servers.create(
      name: 'Guild',
      description: 'test',
      ownerPublicKey: await MasterKey.fromBase64(alice.session.masterPrivateKey).publicKey(),
      public: false,
    );
    final token = 'e2e-invite-${DateTime.now().microsecondsSinceEpoch}';
    await servers.createInvite(serverId, hashToken(token));
    expect((await ServersApi(bob.api).preview(hashToken(token))).name, 'Guild');
    final joined = await ServersApi(bob.api).join(tokenHash: hashToken(token));
    expect(joined.serverId, serverId);
    expect(joined.receipt!.userId, bob.session.userId);
    expect(await MasterKey.verify(await servers.receiptKey(), joined.receipt!.signedText, joined.receipt!.signature), isTrue);
    expect((await ServersApi(bob.api).mine()).single.id, serverId);

    await aliceNode.dispose();
    await bobNode.dispose();

    final reset = Account.create();
    final restored = await reset.auth.resetWithRecoveryCode(alice.session.loginId, 'alice password 2', registered.recoveryCode);
    expect(restored.session.userId, alice.session.userId);
    expect(restored.session.masterPrivateKey, alice.session.masterPrivateKey);
    await expectLater(alice.api.get('/api/auth/me'), throwsA(isA<ApiException>()));
    await expectLater(reset.auth.resetWithRecoveryCode(alice.session.loginId, 'x password 3', 'AAAA-BBBB-CCCC-DDDD-EEEE-FFFF'), throwsA(isA<ApiException>()));
  });

  test('saved messages travel directly between two devices of the same account', () async {
    final phone = Account.create();
    phone.session = (await phone.auth.register('Carol', 'carol password 1')).session;
    final laptop = Account.create(storage: SecondDeviceStorage());
    laptop.session = await laptop.auth.login(phone.session.loginId, 'carol password 1');
    final userId = phone.session.userId;
    expect(await laptop.store.hardwareId(), isNot(await phone.store.hardwareId()));

    Future<(Node, SavedNotesStore, NotesSync)> device(Account account) async {
      final store = SavedNotesStore(MemoryJsonStore());
      late final NotesSync sync;
      final node = await connect(
        account,
        before: (chat, transport) {
          sync = NotesSync(userId: userId, store: store, send: (type, body) => chat.sendLive(userId, type, body));
          for (final type in NotesSync.frames) {
            chat.handle(type, (sender, body, {required copy}) async {
              if (!copy) await sync.onFrame(sender, type, body);
            });
          }
          transport.peerReady.listen(sync.peerReady);
        },
      );
      return (node, store, sync);
    }

    final (phoneNode, phoneNotes, phoneSync) = await device(phone);
    final early = ChatMessage(id: 'early-note', text: 'written while the laptop was off', sentAt: 1, senderId: userId);
    await phoneNotes.add(early);
    await phoneSync.added(early);
    final (laptopNode, laptopNotes, laptopSync) = await device(laptop);
    await eventually(() => phoneNode.transport.openDevices(userId).isNotEmpty ? true : null, 'link between own devices');
    await until(() async => (await laptopNotes.all()).isNotEmpty, 'note reaches the laptop');
    expect((await laptopNotes.all()).single.text, 'written while the laptop was off');

    final at = await laptopNotes.remove('early-note');
    await laptopSync.removed('early-note', at!);
    await until(() async => (await phoneNotes.all()).isEmpty, 'deletion reaches the phone');
    expect(await SavedNotesService(phone.api, phone.session.masterPrivateKey).list(userId), isEmpty);
    await laptopNode.dispose();
    await phoneNode.dispose();
  });

  test('signed updates published with releasectl reach the client', () async {
    final publicKey = Platform.environment['NULLPEER_RELEASE_PUBLIC_KEY'];
    final releasectl = Platform.environment['NULLPEER_RELEASECTL'];
    if (publicKey == null || releasectl == null) {
      markTestSkipped('set NULLPEER_RELEASE_PUBLIC_KEY and NULLPEER_RELEASECTL to exercise publishing');
      return;
    }
    final artifact = File('${Directory.systemTemp.path}/nullpeer-e2e-${DateTime.now().millisecondsSinceEpoch}.so')
      ..writeAsBytesSync(List.generate(4096, (i) => i % 251));
    final build = DateTime.now().millisecondsSinceEpoch % 1000000000;
    const patch = 1;
    final result = await Process.run(releasectl, [
      'publish',
      '-server',
      server,
      '-key',
      Platform.environment['NULLPEER_RELEASE_KEY']!,
      '-platform',
      'linux',
      '-kind',
      'patch',
      '-version',
      '9.0.0',
      '-build',
      '$build',
      '-patch',
      '$patch',
      '-arch',
      'x86_64',
      '-file',
      artifact.path,
      '-title',
      'E2E patch',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    final platform = Collecting(build);
    final updates = UpdateService(api: ApiClient(server), publicKey: publicKey, platform: platform);
    final offer = await updates.check(await platform.installed());
    expect(offer, isNotNull);
    expect(offer!.release.patch, patch);
    await updates.install(offer, (_, _) {});
    expect(platform.bytes, 4096);
    final forged = UpdateService(api: ApiClient(server), publicKey: 'UZf4aHl4nZNUaQ/kfJHt/XSc1k9CL2LEjVM5lNfi7AA=', platform: platform);
    await expectLater(forged.check(await platform.installed()), throwsA(isA<UpdateException>()));
  });
}
