import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../../core/crypto/aead.dart';
import '../../../core/crypto/identity.dart';
import '../../security/services/double_ratchet_service.dart';
import 'key_directory.dart';

class MessageCipher {
  MessageCipher({required this.userId, required this.identity, this.ratchet});

  final String userId;
  final DeviceIdentity identity;
  final DoubleRatchetService? ratchet;

  static const version = 1;
  static final _x25519 = X25519();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static String context(String senderUser, String senderDevice, String recipientUser, String recipientDevice) =>
      'nullpeer-dm-v1|$senderUser|$senderDevice|$recipientUser|$recipientDevice';

  Future<SecretKey> _key(String peerEncryptionKey, String info) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: identity.encryptionPair,
      remotePublicKey: SimplePublicKey(base64Decode(peerEncryptionKey), type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(secretKey: shared, nonce: utf8.encode('nullpeer-dm-salt-v1'), info: utf8.encode(info));
  }

  bool get forwardSecrecy => ratchet != null;

  Future<Map<String, dynamic>> encrypt(String recipientUserId, PublicDevice recipient, Map<String, dynamic> message, {bool forwardSecret = false}) async {
    final engine = ratchet;
    if (forwardSecret && engine != null && recipient.proto >= 2) {
      return engine.encrypt(
        peerUserId: recipientUserId,
        peerDeviceId: recipient.deviceId,
        peerIdentity: SimplePublicKey(base64Decode(recipient.encryptionKey), type: KeyPairType.x25519),
        plaintext: utf8.encode(jsonEncode(message)),
      );
    }
    final info = context(userId, identity.deviceId, recipientUserId, recipient.deviceId);
    final aad = utf8.encode(info);
    final sealed = await Aead.seal(await _key(recipient.encryptionKey, info), utf8.encode(jsonEncode(message)), aad: aad);
    return {
      'v': version,
      'ciphertext': base64Encode(sealed),
      'signature': await identity.sign([...aad, ...sealed]),
    };
  }

  Future<Map<String, dynamic>?> decrypt(String senderUserId, PublicDevice sender, Object? payload) async {
    if (payload is! Map) return null;
    final v = payload['v'];
    if (v == 2) {
      final engine = ratchet;
      if (engine == null) return null;
      final fromDev = payload['from_dev']?.toString();
      if (fromDev != sender.deviceId) return null;
      final bytes = await engine.decrypt(
        peerUserId: senderUserId,
        peerIdentity: SimplePublicKey(base64Decode(sender.encryptionKey), type: KeyPairType.x25519),
        packet: payload.cast<String, dynamic>(),
      );
      if (bytes == null) return null;
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    }
    if (v != version) return null;
    final ciphertext = payload['ciphertext'];
    final signature = payload['signature'];
    if (ciphertext is! String || signature is! String) return null;
    final info = context(senderUserId, sender.deviceId, userId, identity.deviceId);
    final aad = utf8.encode(info);
    final List<int> sealed;
    try {
      sealed = base64Decode(ciphertext);
    } on FormatException {
      return null;
    }
    if (!await DeviceIdentity.verify(sender.signingKey, [...aad, ...sealed], signature)) return null;
    try {
      final plain = await Aead.open(await _key(sender.encryptionKey, info), sealed, aad: aad);
      final decoded = jsonDecode(utf8.decode(plain));
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<bool> lostSession(String senderUserId, Object? payload) async {
    final engine = ratchet;
    if (engine == null || payload is! Map) return false;
    return engine.lostSession(peerUserId: senderUserId, packet: payload.cast<String, dynamic>());
  }

  Future<void> resetSession(String peerUserId, String peerDeviceId) async {
    await ratchet?.reset(peerUserId, peerDeviceId);
  }
}
