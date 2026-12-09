import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show SecretBoxAuthenticationError;

import 'aes_gcm.dart';

class SegmentedMedia {
  SegmentedMedia._();

  static const segmentSize = 256 << 10;
  static const macLength = 16;
  static const hashLength = 32;
  static final _label = utf8.encode('nullpeer-media-v2');

  static int count(int size) => size <= 0 ? 0 : (size + segmentSize - 1) ~/ segmentSize;

  static int plainLength(int size, int index) {
    final start = index * segmentSize;
    final end = start + segmentSize > size ? size : start + segmentSize;
    return end - start;
  }

  static int sealedLength(int size, int index) => plainLength(size, index) + macLength;

  static Uint8List _position(int index, int length) {
    final data = ByteData(length)
      ..setUint32(0, index ~/ 0x100000000)
      ..setUint32(4, index % 0x100000000);
    return data.buffer.asUint8List();
  }

  static List<int> _nonce(int index) => _position(index, 12);

  static List<int> _aad(int index, bool last) => [..._label, ..._position(index, 8), last ? 1 : 0];

  static Future<Uint8List> seal(List<int> key, int index, bool last, List<int> plain) => AesGcm256.encrypt(key, _nonce(index), plain, aad: _aad(index, last));

  static Future<Uint8List?> open(List<int> key, int index, bool last, Uint8List sealed) async {
    if (sealed.length < macLength) return null;
    try {
      return await AesGcm256.decrypt(key, _nonce(index), sealed, aad: _aad(index, last));
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  static Uint8List hash(List<int> sealed) => Uint8List.fromList(sha256.convert(sealed).bytes);

  static String digestOf(List<int> manifest) => sha256.convert(manifest).toString();

  static bool matches(Uint8List manifest, int index, Uint8List sealed) {
    final expected = Uint8List.sublistView(manifest, index * hashLength, (index + 1) * hashLength);
    final actual = hash(sealed);
    var difference = 0;
    for (var position = 0; position < hashLength; position++) {
      difference |= expected[position] ^ actual[position];
    }
    return difference == 0;
  }
}
