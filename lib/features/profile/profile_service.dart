import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:image/image.dart' as img;

import '../../core/api_client.dart';
import '../../core/crypto/aead.dart';
import 'profile.dart';

class ProfileService {
  ProfileService(this._api, this._masterPrivateKey);

  final ApiClient _api;
  final String _masterPrivateKey;
  SecretKey? _key;

  static const _prefix = 'enc1:';
  static const avatarSize = 256;

  Future<SecretKey> _secret() async => _key ??= await Hkdf(
    hmac: Hmac.sha256(),
    outputLength: 32,
  ).deriveKey(secretKey: SecretKey(base64Decode(_masterPrivateKey)), nonce: utf8.encode('nullpeer-profile-v1'));

  Future<String> _open(String value) async {
    if (!value.startsWith(_prefix)) return '';
    try {
      return await Aead.openText(await _secret(), value.substring(_prefix.length));
    } on SecretBoxAuthenticationError {
      return '';
    } on FormatException {
      return '';
    }
  }

  Future<Profile> load() async {
    final response = await _api.getJson('/api/social/profile');
    final displayName = await _open(response['display_name'] as String? ?? '');
    final note = await _open(response['note'] as String? ?? '');
    final photo = await _open(response['photo'] as String? ?? '');
    return Profile(displayName: displayName, note: note, photo: photo, updatedAt: (response['profile_updated_at'] as num?)?.toInt() ?? 0);
  }

  Future<void> clear() => _api.delete('/api/social/profile');

  static String? encodeAvatar(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final side = decoded.width < decoded.height ? decoded.width : decoded.height;
    final square = img.copyCrop(decoded, x: (decoded.width - side) ~/ 2, y: (decoded.height - side) ~/ 2, width: side, height: side);
    final resized = img.copyResize(square, width: avatarSize, height: avatarSize, interpolation: img.Interpolation.cubic);
    return base64Encode(img.encodeJpg(resized, quality: 82));
  }
}
