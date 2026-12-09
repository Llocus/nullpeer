import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class PinStore {
  Future<String?> read(String userId);
  Future<void> write(String userId, String key);
}

class SharedPrefsPinStore implements PinStore {
  SharedPrefsPinStore([this.ownerId = 'default']);

  final String ownerId;

  String get _pinKey => 'nullpeer.pins.$ownerId';

  @override
  Future<String?> read(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pinKey);
    if (raw == null) return null;
    try {
      final map = (jsonDecode(raw) as Map).cast<String, String>();
      return map[userId];
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String userId, String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pinKey);
    final map = <String, String>{};
    if (raw != null) {
      try {
        map.addAll((jsonDecode(raw) as Map).cast<String, String>());
      } catch (_) {}
    }
    if (key.isEmpty) {
      map.remove(userId);
    } else {
      map[userId] = key;
    }
    await prefs.setString(_pinKey, jsonEncode(map));
  }
}

class KeyVerificationService {
  static final _ed25519 = DartCryptography().ed25519();
  static PinStore pins = SharedPrefsPinStore();

  static final ValueNotifier<String?> keyChanged = ValueNotifier(null);

  KeyVerificationService(PinStore store) {
    pins = store;
  }

  static Future<List<Map<String, dynamic>>> filterTrustedDevices(String userId, List<Map<String, dynamic>> devices) async {
    final valid = <Map<String, dynamic>>[];
    for (final d in devices) {
      try {
        final sign = base64Decode(d['sign_pub_key'].toString());
        final e2e = base64Decode(d['e2e_pub_key'].toString());
        final sig = base64Decode(d['signature'].toString());
        if (sign.length != 32 || e2e.length != 32) continue;
        final ok = await _ed25519.verify(
          e2e,
          signature: Signature(sig, publicKey: SimplePublicKey(sign, type: KeyPairType.ed25519)),
        );
        if (ok) valid.add(d);
      } catch (_) {}
    }
    if (valid.isEmpty) return valid;

    var pinned = await pins.read(userId);
    if (pinned == null || pinned.isEmpty) {
      pinned = valid.first['sign_pub_key'].toString();
      await pins.write(userId, pinned);
    }

    final trusted = valid.where((d) => d['sign_pub_key'] == pinned).toList();
    if (trusted.length < valid.length) {
      if (kDebugMode) {
        debugPrint('🚨 [KeyVerification] Signing key for $userId changed!');
      }
      keyChanged.value = userId;
    }
    return trusted;
  }

  static Future<void> acceptNewKey(String userId) async {
    final pending = await pins.read('$_pendingPrefix$userId');
    if (pending != null && pending.isNotEmpty) {
      await pins.write(userId, pending);
      await pins.write('$_pendingPrefix$userId', '');
    } else {
      await pins.write(userId, '');
    }
    if (keyChanged.value == userId) keyChanged.value = null;
  }

  static const String _attestationType = 'nullpeer-attestation-v1';
  static const String _pendingPrefix = 'pending_';

  static String _attestationMessage(String issuer, String subject, String keyB64) => '$_attestationType|$issuer|$subject|$keyB64';

  static Future<String> createAttestation({
    required String issuerId,
    required SimpleKeyPair signingKey,
    required String subjectId,
    required String subjectSignPubB64,
  }) async {
    final signature = await _ed25519.sign(utf8.encode(_attestationMessage(issuerId, subjectId, subjectSignPubB64)), keyPair: signingKey);
    return jsonEncode({'e': issuerId, 's': subjectId, 'k': subjectSignPubB64, 'sig': base64Encode(signature.bytes)});
  }

  static Future<bool> receiveAttestation(String senderId, String payload, {required String myId}) async {
    try {
      final j = jsonDecode(payload);
      if (j is! Map) return false;
      final issuer = j['e']?.toString();
      final subject = j['s']?.toString();
      final key = j['k']?.toString();
      final sig = j['sig']?.toString();
      if (issuer == null || subject == null || key == null || sig == null) {
        return false;
      }
      if (issuer != senderId) return false;
      if (subject == myId || subject == issuer) return false;

      final issuerKey = await pins.read(issuer);
      if (issuerKey == null || issuerKey.isEmpty) return false;
      if (base64Decode(issuerKey).length != 32) return false;

      final valid = await _ed25519.verify(
        utf8.encode(_attestationMessage(issuer, subject, key)),
        signature: Signature(base64Decode(sig), publicKey: SimplePublicKey(base64Decode(issuerKey), type: KeyPairType.ed25519)),
      );
      if (!valid) return false;

      final pinned = await pins.read(subject);
      if (pinned == null || pinned.isEmpty) {
        await pins.write(subject, key);
        return true;
      }
      if (pinned == key) return true;
      await pins.write('$_pendingPrefix$subject', key);
      keyChanged.value = subject;
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<String> computeFingerprint(String keyA, String keyB) async {
    final both = [keyA, keyB]..sort();
    final hash = await Sha256().hash(utf8.encode('nullpeer-safety-v1|${both[0]}|${both[1]}'));
    final b = hash.bytes;
    final groups = <String>[];
    for (var i = 0; i < 6; i++) {
      final n = ((b[i * 4] << 24) | (b[i * 4 + 1] << 16) | (b[i * 4 + 2] << 8) | b[i * 4 + 3]) & 0x7fffffff;
      groups.add((n % 100000).toString().padLeft(5, '0'));
    }
    return groups.join(' ');
  }

  static Future<String?> safetyNumber(String mySignPubB64, String contactId, {String? contactKey}) async {
    final key = contactKey ?? await pins.read(contactId);
    if (key == null || key.isEmpty) return null;
    return computeFingerprint(mySignPubB64, key);
  }

  static Future<bool> markAsVerified(String mySignPubB64, String contactId, {String? contactKey}) async {
    final code = await safetyNumber(mySignPubB64, contactId, contactKey: contactKey);
    if (code == null) return false;
    await pins.write('verified_$contactId', code);
    return true;
  }

  static Future<void> unmarkVerified(String contactId) => pins.write('verified_$contactId', '');

  static Future<bool> isVerified(String mySignPubB64, String contactId) async {
    final current = await safetyNumber(mySignPubB64, contactId);
    final confirmed = await pins.read('verified_$contactId');
    return current != null && confirmed == current;
  }
}
