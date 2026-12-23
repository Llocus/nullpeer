import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/core/crypto/aead.dart';
import 'package:nullpeer/core/crypto/kdf.dart';
import 'package:nullpeer/core/storage/blob_store.dart';
import 'package:nullpeer/core/storage/media_vault.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

final mediaAad = utf8.encode('nullpeer-media-v1');

Future<(String, List<int>, List<int>, String)> seal(Uint8List plain) async {
  final key = Kdf.randomBytes(32);
  final nonce = Kdf.randomBytes(12);
  final sealed = await Aead.sealWithNonce(SecretKey(key), nonce, plain, aad: mediaAad);
  final id = [for (final byte in Kdf.randomBytes(16)) byte.toRadixString(16).padLeft(2, '0')].join();
  return (id, key, nonce, sha256.convert(sealed).toString());
}

class VisibleStore implements BlobStore {
  final blobs = <String, Uint8List>{};

  @override
  Future<void> put(String id, Uint8List bytes, {bool durable = true}) async => blobs[id] = bytes;

  @override
  Future<Uint8List?> get(String id) async => blobs[id];

  @override
  Future<void> delete(String id) async => blobs.remove(id);
}

void main() {
  late VisibleStore backing;
  late DateTime clock;
  MediaVault vault() => MediaVault(backing, () async => SecretKey(List.filled(32, 7)), now: () => clock);

  setUp(() {
    backing = VisibleStore();
    clock = DateTime(2026, 1, 1);
  });

  Future<String> put(MediaVault target, Uint8List plain, {String mime = 'application/octet-stream'}) async {
    final (id, key, nonce, digest) = await seal(plain);
    await target.store(blobId: id, plaintext: plain, key: key, nonce: nonce, digest: digest, mime: mime);
    return id;
  }

  test('identical media from different senders is stored once and served byte for byte', () async {
    final store = vault();
    final photo = Uint8List.fromList(List.generate(50000, (index) => (index * 7) % 256));
    final first = await put(store, photo, mime: 'image/jpeg');
    final second = await put(store, photo, mime: 'image/jpeg');
    final usage = await store.usage();
    expect(usage.files, 2);
    expect(usage.logical, 100000);
    expect(usage.stored, lessThan(51000));
    expect(usage.saved, greaterThan(49000));
    expect(await store.plaintext(first), photo);
    expect(await store.plaintext(second), photo);

    await store.delete(first);
    expect(await store.plaintext(second), photo);
    await store.delete(second);
    expect((await store.usage()).stored, 0);
  });

  test('rebuilt ciphertext matches the original digest so peers can verify it', () async {
    final store = vault();
    final plain = Uint8List.fromList(utf8.encode('hello ' * 1000));
    final (id, key, nonce, digest) = await seal(plain);
    await store.store(blobId: id, plaintext: plain, key: key, nonce: nonce, digest: digest, mime: 'text/plain');
    final sealed = await store.get(id);
    expect(sha256.convert(sealed!).toString(), digest);
    expect(await Aead.open(SecretKey(key), sealed, aad: mediaAad), plain);
  });

  test('compressible files shrink, already compressed media is left alone, nothing is stored in clear', () async {
    final store = vault();
    final text = Uint8List.fromList(utf8.encode('the same secret line\n' * 4000));
    await put(store, text, mime: 'text/plain');
    final compressed = await store.usage();
    expect(compressed.stored, lessThan(text.length ~/ 10));
    for (final blob in backing.blobs.values) {
      expect(utf8.decode(blob, allowMalformed: true), isNot(contains('secret line')));
    }
    final jpeg = vault();
    backing = VisibleStore();
    final random = Uint8List.fromList(Kdf.randomBytes(20000));
    await put(jpeg, random, mime: 'image/jpeg');
    expect((await jpeg.usage()).stored, greaterThanOrEqualTo(20000));
  });

  test('the index survives a restart and tampered content is dropped', () async {
    final store = vault();
    final plain = Uint8List.fromList(utf8.encode('keep me ' * 300));
    final id = await put(store, plain, mime: 'text/plain');
    await store.setPermanent(id, true);
    await store.flush();

    final reopened = vault();
    expect(await reopened.plaintext(id), plain);
    expect(await reopened.isPermanent(id), isTrue);

    final other = MediaVault(backing, () async => SecretKey(List.filled(32, 8)));
    expect(await other.plaintext(id), isNull);
  });

  test('cleanup removes old and least recently used media but keeps permanent files', () async {
    final store = vault();
    final ids = <String>[];
    for (var index = 0; index < 4; index++) {
      ids.add(await put(store, Uint8List.fromList(Kdf.randomBytes(10000)), mime: 'image/jpeg'));
      clock = clock.add(const Duration(days: 10));
    }
    await store.setPermanent(ids[0], true);
    expect(await store.enforce(maxAge: const Duration(days: 25)), greaterThan(10000));
    expect(await store.contains(ids[0]), isTrue);
    expect(await store.contains(ids[1]), isFalse);
    expect(await store.contains(ids[2]), isTrue);

    await store.plaintext(ids[2]);
    clock = clock.add(const Duration(days: 1));
    expect(await store.enforce(maxBytes: 25000), greaterThan(0));
    expect(await store.contains(ids[0]), isTrue);
    expect(await store.contains(ids[2]), isTrue);
    expect(await store.contains(ids[3]), isFalse);

    expect(await store.enforce(maxBytes: 1, keep: {ids[2]}), 0);
    expect(await store.contains(ids[2]), isTrue);
  });
}
