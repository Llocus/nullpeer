import 'dart:typed_data';

import 'package:nullpeer/core/crypto/aead.dart';
import 'package:nullpeer/core/crypto/segmented_media.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = List<int>.generate(32, (index) => index);
  final plain = Uint8List.fromList(List<int>.generate(300000, (index) => index % 251));
  final aad = [1, 2, 3];

  test('what older versions sealed still opens, and what is sealed now opens with the old code', () async {
    final legacy = await AesGcm.with256bits().encrypt(plain, secretKey: SecretKey(key), aad: aad);
    expect(await Aead.open(SecretKey(key), legacy.concatenation(), aad: aad), plain);
    final sealed = await Aead.seal(SecretKey(key), plain, aad: aad);
    final box = SecretBox.fromConcatenation(sealed, nonceLength: 12, macLength: 16);
    expect(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key), aad: aad), plain);
  });

  test('tampered data, wrong keys and wrong context are refused the same way as before', () async {
    final sealed = Uint8List.fromList(await Aead.seal(SecretKey(key), plain, aad: aad));
    sealed[40] ^= 1;
    await expectLater(Aead.open(SecretKey(key), sealed, aad: aad), throwsA(isA<SecretBoxAuthenticationError>()));
    final good = await Aead.seal(SecretKey(key), plain, aad: aad);
    await expectLater(Aead.open(SecretKey(List.filled(32, 9)), good, aad: aad), throwsA(isA<SecretBoxAuthenticationError>()));
    await expectLater(Aead.open(SecretKey(key), good, aad: [9]), throwsA(isA<SecretBoxAuthenticationError>()));
  });

  test('media segments match the format older versions produce and read', () async {
    final segment = Uint8List.sublistView(plain, 0, SegmentedMedia.segmentSize);
    final sealed = await SegmentedMedia.seal(key, 3, false, segment);
    final legacy = await AesGcm.with256bits().encrypt(
      segment,
      secretKey: SecretKey(key),
      nonce: [0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0],
      aad: [...'nullpeer-media-v2'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 3, 0],
    );
    expect(sealed, [...legacy.cipherText, ...legacy.mac.bytes]);
    expect(await SegmentedMedia.open(key, 3, false, sealed), segment);
    expect(await SegmentedMedia.open(key, 3, true, sealed), isNull);
  });
}
