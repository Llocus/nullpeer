import 'dart:io' as io;
import 'dart:typed_data';

import 'package:nullpeer/core/crypto/segmented_media.dart';
import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/media_vault.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/services/blob_exchange.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/message_cipher.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/loopback.dart';
import 'chat_test.dart' show Directory, TestUser;

class TamperingVault implements BlobSource, SegmentSource {
  TamperingVault(this.inner);

  final MediaVault inner;
  bool tamper = false;
  final requested = <int>[];

  @override
  Future<Uint8List?> get(String id) => inner.get(id);

  @override
  Future<Uint8List?> manifest(String blobId) => inner.manifest(blobId);

  @override
  Future<Uint8List?> sealedSegments(String blobId, int from, int count) async {
    requested.addAll([for (var index = from; index < from + count; index++) index]);
    final bytes = await inner.sealedSegments(blobId, from, count);
    if (bytes == null || !tamper) return bytes;
    return Uint8List.fromList(bytes)..[5] ^= 1;
  }
}

class Node {
  Node(this.vault, this.source, this.exchange, this.media);

  final MediaVault vault;
  final TamperingVault source;
  final BlobExchange exchange;
  final MediaService media;
}

Uint8List pattern(int length) => Uint8List.fromList(List.generate(length, (index) => (index * 31 + index ~/ 7) % 256));

void main() {
  group('segmented media', () {
    test('segments open only at their own position', () async {
      final key = List.filled(32, 3);
      final plain = pattern(1000);
      final sealed = await SegmentedMedia.seal(key, 4, false, plain);
      expect(sealed.length, 1000 + SegmentedMedia.macLength);
      expect(await SegmentedMedia.open(key, 4, false, sealed), plain);
      expect(await SegmentedMedia.open(key, 5, false, sealed), isNull);
      expect(await SegmentedMedia.open(key, 4, true, sealed), isNull);
      expect(await SegmentedMedia.seal(key, 4, false, plain), sealed);
      expect(SegmentedMedia.count(SegmentedMedia.segmentSize * 2 + 1), 3);
      expect(SegmentedMedia.plainLength(SegmentedMedia.segmentSize * 2 + 1, 2), 1);
    });

    test('large files of any kind are streamed', () {
      expect(Attachment.shouldStream('video/mp4', Attachment.streamThreshold + 1), isTrue);
      expect(Attachment.shouldStream('video/mp4', Attachment.streamThreshold), isFalse);
      expect(Attachment.shouldStream('application/zip', Attachment.maxSize), isFalse);
      expect(Attachment.shouldStream('application/zip', Attachment.maxSize + 1), isTrue);
      final json = {
        'blob': 'a' * 32,
        'key': 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=',
        'digest': 'b' * 64,
        'name': 'film.mp4',
        'mime': 'video/mp4',
        'size': 100 << 20,
        'kind': 'file',
        'streamed': true,
      };
      expect(Attachment.fromJson(json)?.streamed, isTrue);
      expect(Attachment.fromJson({...json, 'streamed': false}), isNull);
      expect(Attachment.fromJson({...json, 'mime': 'application/zip', 'size': 20 * 1024 * 1024 * 1024})?.size, 20 * 1024 * 1024 * 1024);
      expect(Attachment.fromJson({...json, 'size': Attachment.maxStreamSize + 1}), isNull);
    });
  });

  group('vault', () {
    test('keeps segments apart, rebuilds the file and removes every piece', () async {
      final backing = MemoryBlobStore();
      final vault = MediaVault(backing, () async => SecretKey(List.filled(32, 7)));
      final key = List.filled(32, 1);
      final size = SegmentedMedia.segmentSize * 2 + 100;
      final bytes = pattern(size);
      await vault.beginStream(blobId: 'c' * 32, key: key, size: size);
      final hashes = BytesBuilder();
      for (var index = 0; index < 3; index++) {
        final plain = Uint8List.sublistView(
          bytes,
          index * SegmentedMedia.segmentSize,
          index * SegmentedMedia.segmentSize + SegmentedMedia.plainLength(size, index),
        );
        hashes.add(SegmentedMedia.hash(await SegmentedMedia.seal(key, index, index == 2, plain)));
        if (index != 1) await vault.putSegment('c' * 32, index, plain);
      }
      final manifest = hashes.takeBytes();
      expect(await vault.setManifest('c' * 32, manifest), isTrue);
      expect(await vault.contains('c' * 32), isFalse);
      expect(await vault.plaintext('c' * 32), isNull);
      expect(await vault.sealedSegments('c' * 32, 0, 2), isNull);
      final first = (await vault.sealedSegments('c' * 32, 0, 1))!;
      expect(SegmentedMedia.matches(manifest, 0, first), isTrue);
      await vault.putSegment('c' * 32, 1, Uint8List.sublistView(bytes, SegmentedMedia.segmentSize, SegmentedMedia.segmentSize * 2));
      expect(await vault.contains('c' * 32), isTrue);
      expect(await vault.plaintext('c' * 32), bytes);
      await vault.flush();
      final reopened = MediaVault(backing, () async => SecretKey(List.filled(32, 7)));
      expect((await reopened.streamState('c' * 32))!.complete, isTrue);
      expect(await reopened.manifest('c' * 32), manifest);
      await reopened.delete('c' * 32);
      await reopened.flush();
      expect(await reopened.contains('c' * 32), isFalse);
    });
  });

  group('peers', () {
    late TestUser alice;
    late TestUser bob;
    late Directory directory;
    late RelayHub hub;
    late LoopbackNetwork network;

    Node node(TestUser user) {
      final transport = PeerTransport(
        userId: user.id,
        relay: hub.join(user.id, user.identity.deviceId),
        keys: KeyDirectory(directory.client(), ownerId: user.id),
        cipher: MessageCipher(userId: user.id, identity: user.identity),
        connector: LoopbackConnector(network),
        ice: () async => const IceConfig(urls: ['turn:relay.test']),
      );
      final vault = MediaVault(MemoryBlobStore(), () async => SecretKey(List.filled(32, user.id.length)));
      final source = TamperingVault(vault);
      final exchange = BlobExchange(transport, source);
      return Node(vault, source, exchange, MediaService(vault)..attach(exchange));
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      alice = await TestUser.create('alice');
      bob = await TestUser.create('bob');
      directory = Directory()
        ..keys['alice'] = await alice.keysJson()
        ..keys['bob'] = await bob.keysJson();
      hub = RelayHub();
      network = LoopbackNetwork();
    });

    test('a long video plays from the middle without fetching the rest, then completes', () async {
      final a = node(alice);
      final b = node(bob);
      final bytes = pattern(Attachment.streamThreshold + SegmentedMedia.segmentSize * 3 + 77);
      final attachment = await a.media.upload(PreparedFile(bytes: bytes, name: 'film.mp4', mime: 'video/mp4', kind: AttachmentKind.file));
      expect(attachment.streamed, isTrue);
      expect(Attachment.fromJson(attachment.toJson()), attachment);

      final media = b.media.stream(attachment, ['alice']);
      final start = SegmentedMedia.segmentSize * 20 + 10;
      await media.ensure(start, start + 1000);
      expect(await media.read(start, start + 1000), Uint8List.sublistView(bytes, start, start + 1000));
      expect(a.source.requested.contains(0), isFalse);
      expect(a.source.requested.contains(20), isTrue);
      final tail = bytes.length - 50;
      expect(await media.read(tail, bytes.length), Uint8List.sublistView(bytes, tail));

      final state = (await b.media.streamState(attachment))!;
      expect(state.complete, isFalse);
      expect(await b.media.download(attachment, holders: ['alice']), bytes);
      expect(b.media.downloads.single.state, DownloadState.done);
      expect(await b.vault.contains(attachment.blobId), isTrue);
    });

    test('a forged segment is rejected and a third peer can stream from the second', () async {
      final a = node(alice);
      final b = node(bob);
      final bytes = pattern(Attachment.streamThreshold + 1234);
      final attachment = await a.media.upload(PreparedFile(bytes: bytes, name: 'talk.mp3', mime: 'audio/mpeg', kind: AttachmentKind.file));
      a.source.tamper = true;
      await expectLater(b.media.stream(attachment, ['alice']).ensure(0, 10), throwsA(isA<MediaException>()));
      expect((await b.media.streamState(attachment))!.available, 0);
      a.source.tamper = false;
      expect(await b.media.download(attachment, holders: ['alice']), bytes);

      final carol = await TestUser.create('carol');
      directory.keys['carol'] = await carol.keysJson();
      final c = node(carol);
      final media = c.media.stream(attachment, ['bob']);
      await media.ensure(0, 100);
      expect(await media.read(0, 100), Uint8List.sublistView(bytes, 0, 100));
    });

    test('a wrong manifest is refused', () async {
      final a = node(alice);
      final b = node(bob);
      final attachment = await a.media.upload(
        PreparedFile(bytes: pattern(Attachment.streamThreshold + 1), name: 'a.mp4', mime: 'video/mp4', kind: AttachmentKind.file),
      );
      final forged = Attachment.fromJson({...attachment.toJson(), 'digest': 'e' * 64})!;
      await expectLater(b.media.stream(forged, ['alice']).ensure(0, 10), throwsA(isA<MediaException>()));
    });

    test('disk-backed file can be streamed without in-memory allocation and assembled directly to file', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('ag_stream_test');
      try {
        final filePath = '${tempDir.path}/large_video.mp4';
        final destPath = '${tempDir.path}/restored_video.mp4';
        final size = Attachment.streamThreshold + 50000;
        final data = pattern(size);
        await io.File(filePath).writeAsBytes(data, flush: true);

        final prepared = await PreparedFile.preparePath(filePath, 'large_video.mp4');
        expect(prepared.bytes.isEmpty, isTrue);
        expect(prepared.length, size);
        expect(prepared.filePath, filePath);

        final seg0 = await prepared.readSegment(0, 100);
        expect(seg0, Uint8List.sublistView(data, 0, 100));

        final a = node(alice);
        final attachment = await a.media.upload(prepared);
        expect(attachment.streamed, isTrue);
        expect(attachment.size, size);

        final b = node(bob);
        await b.media.saveToFile(attachment, destPath, holders: ['alice']);
        expect(await io.File(destPath).exists(), isTrue);
        expect(await io.File(destPath).readAsBytes(), data);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
