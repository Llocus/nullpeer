import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

class DeviceIdentity {
  DeviceIdentity._(this.deviceId, this.signingPair, this.encryptionPair);

  final String deviceId;
  final SimpleKeyPair signingPair;
  final SimpleKeyPair encryptionPair;

  static final _ed25519 = Ed25519();
  static final _x25519 = X25519();

  static Future<DeviceIdentity> create({required String userId, required String masterPrivateKey, required String hardwareId}) async {
    final deviceId = deriveDeviceId(hardwareId, masterPrivateKey);
    final signingSeed = sha256.convert(utf8.encode('nullpeer-signing|$userId|$deviceId|$masterPrivateKey')).bytes;
    final encryptionSeed = sha256.convert(utf8.encode('nullpeer-encryption|$userId|$deviceId|$masterPrivateKey')).bytes;
    return DeviceIdentity._(deviceId, await _ed25519.newKeyPairFromSeed(signingSeed), await _x25519.newKeyPairFromSeed(encryptionSeed));
  }

  static String deriveDeviceId(String hardwareId, String masterPrivateKey) {
    final digest = sha256.convert(utf8.encode('$hardwareId|$masterPrivateKey')).toString();
    return '${hardwareId.split('_').first}_${digest.substring(0, 32)}';
  }

  static const protocol = 2;

  static String registrationMessage(String userId, String deviceId, String signingKey, String encryptionKey) =>
      'nullpeer-device-v1|$userId|$deviceId|$signingKey|$encryptionKey';

  static String protocolRegistrationMessage(String userId, String deviceId, String signingKey, String encryptionKey, int protocol) =>
      'nullpeer-device-v2|$userId|$deviceId|$signingKey|$encryptionKey|$protocol';

  Future<String> signingPublicKey() async => base64Encode((await signingPair.extractPublicKey()).bytes);

  Future<String> encryptionPublicKey() async => base64Encode((await encryptionPair.extractPublicKey()).bytes);

  Future<String> sign(List<int> data) async => base64Encode((await _ed25519.sign(data, keyPair: signingPair)).bytes);

  static Future<bool> verify(String publicKey, List<int> data, String signature) async {
    try {
      return await _ed25519.verify(
        data,
        signature: Signature(base64Decode(signature), publicKey: SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519)),
      );
    } on FormatException {
      return false;
    }
  }
}
