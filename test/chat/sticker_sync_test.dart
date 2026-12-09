import 'dart:async';
import 'dart:convert';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/services/sticker_library.dart';
import 'package:nullpeer/features/chat/services/sticker_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Attachment image(String seed) => Attachment(
  blobId: seed * 32,
  key: base64Encode(List.filled(32, 1)),
  digest: seed * 64,
  name: 'sticker.png',
  mime: 'image/png',
  size: 10,
  kind: AttachmentKind.image,
  preview: base64Encode(List.filled(20000, seed.codeUnitAt(0))),
);

class Device {
  Device(String name, this.network, {this.sender = 'alice'}) : library = StickerLibrary('alice-$name', clock: () => network.clock++);

  final Network network;
  final String sender;
  final StickerLibrary library;
  final fetched = <String>[];
  late final StickerSync sync = StickerSync(
    userId: 'alice',
    library: library,
    send: (type, body) async {
      if (!network.online) return false;
      network.frames++;
      final copy = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
      for (final other in network.devices.where((device) => device != this)) {
        scheduleMicrotask(() => other.sync.onFrame(sender, type, copy));
      }
      return true;
    },
    fetch: (attachment) async => fetched.add(attachment.blobId),
  );

  Future<Set<String>> ids() async => {for (final sticker in await library.load()) sticker.id};
}

class Network {
  final devices = <Device>[];
  var online = true;
  var clock = 1000;
  var frames = 0;
}

Future<void> settle() async {
  for (var round = 0; round < 100; round++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('the devices of one account share saved stickers, removals and words directly', () async {
    final network = Network();
    final pc = Device('pc', network);
    final phone = Device('phone', network);
    network.devices.addAll([pc, phone]);
    network.online = false;
    final a = await pc.library.add(image('a'));
    final b = await pc.library.add(image('b'));
    final c = await phone.library.add(image('c'));
    for (var index = 0; index < 10; index++) {
      await pc.library.add(image('$index'));
    }
    pc.sync;
    phone.sync;
    await settle();

    network.online = true;
    phone.sync.peerReady('alice');
    await settle();
    expect(await phone.ids(), await pc.ids());
    expect(await pc.ids(), containsAll([a.id, b.id, c.id]));
    expect(phone.fetched, containsAll([a.id, b.id]));
    expect(pc.fetched, [c.id]);

    await phone.library.remove(a.id);
    await pc.library.setWords(b.id, 'bom dia');
    await settle();
    expect(await pc.ids(), isNot(contains(a.id)));
    expect((await phone.library.byIds([b.id])).single.words, 'bom dia');

    network.online = false;
    await pc.library.add(image('a'));
    await phone.library.remove(c.id);
    await settle();
    network.online = true;
    pc.sync.peerReady('alice');
    await settle();
    expect(await phone.ids(), contains(a.id));
    expect(await pc.ids(), isNot(contains(c.id)));
    expect(await pc.ids(), await phone.ids());

    final reloaded = StickerLibrary('alice-phone');
    expect({for (final sticker in await reloaded.load()) sticker.id}, await phone.ids());
  });

  test('a sticker list saved before sync existed still loads', () async {
    FlutterSecureStorage.setMockInitialValues({
      'nullpeer.stickers.alice': jsonEncode([
        {'attachment': image('a').toJson(), 'words': 'oi', 'added_at': 5},
      ]),
    });
    final versions = await StickerLibrary('alice').versions();
    expect(versions.values.single, (at: 5, removed: false));
  });

  test('stickers from another account are ignored', () async {
    final network = Network();
    final mine = Device('pc', network);
    final stranger = Device('x', network, sender: 'mallory');
    network.devices.addAll([mine, stranger]);
    await stranger.library.add(image('z'));
    await settle();
    mine.sync.peerReady('alice');
    stranger.sync.peerReady('alice');
    await settle();
    expect(await mine.ids(), isEmpty);
  });
}
