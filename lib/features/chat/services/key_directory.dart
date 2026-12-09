import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/api_client.dart';
import '../../../core/crypto/identity.dart';
import '../../../core/crypto/master_key.dart';

class PublicDevice {
  const PublicDevice({required this.deviceId, required this.signingKey, required this.encryptionKey, this.proto = 1});

  final String deviceId;
  final String signingKey;
  final String encryptionKey;
  final int proto;
}

class UserKeys {
  const UserKeys({required this.userId, required this.masterPublicKey, required this.devices});

  final String userId;
  final String masterPublicKey;
  final List<PublicDevice> devices;

  PublicDevice? device(String deviceId) {
    for (final device in devices) {
      if (device.deviceId == deviceId) return device;
    }
    return null;
  }
}

class IdentityChangedException implements Exception {
  const IdentityChangedException(this.userId);

  final String userId;
}

class KeyDirectory {
  KeyDirectory(this._api, {required this.ownerId, Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  final ApiClient _api;
  final String ownerId;
  final Future<SharedPreferences> Function() _preferences;
  final Map<String, UserKeys> _cache = {};
  final Map<String, DateTime> _fetchedAt = {};
  final Map<String, Future<UserKeys>> _inFlight = {};

  static const _maxAge = Duration(minutes: 5);

  String get _pinKey => 'nullpeer.pins.$ownerId';

  Future<Map<String, String>> _pins() async {
    final raw = (await _preferences()).getString(_pinKey);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map).cast<String, String>();
  }

  Future<void> _savePins(Map<String, String> pins) async => (await _preferences()).setString(_pinKey, jsonEncode(pins));

  Future<UserKeys> keysFor(String userId, {bool refresh = false}) async {
    final cached = _cache[userId];
    final fetched = _fetchedAt[userId];
    if (!refresh && cached != null && fetched != null && DateTime.now().difference(fetched) < _maxAge) return cached;
    if (!refresh && _inFlight.containsKey(userId)) {
      return await _inFlight[userId]!;
    }

    Future<UserKeys> fetch() async {
      try {
        final response = await _api.getJson('/api/auth/keys/$userId');
        final masterPublicKey = response['master_public_key'] as String;
        final pins = await _pins();
        final pinned = pins[userId];
        if (pinned == null) {
          pins[userId] = masterPublicKey;
          await _savePins(pins);
        } else if (pinned != masterPublicKey) {
          throw IdentityChangedException(userId);
        }
        final devices = <PublicDevice>[];
        for (final raw in (response['devices'] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final deviceId = raw['device_id'] as String;
          final signingKey = raw['signing_key'] as String;
          final encryptionKey = raw['encryption_key'] as String;
          final claimed = raw['protocol'] is int ? raw['protocol'] as int : 1;
          final signature = raw['signature'] as String;
          final signedProtocol =
              claimed >= 2 &&
              await MasterKey.verify(
                masterPublicKey,
                DeviceIdentity.protocolRegistrationMessage(userId, deviceId, signingKey, encryptionKey, claimed),
                signature,
              );
          final proto = signedProtocol ? claimed : 1;
          final attested =
              signedProtocol ||
              await MasterKey.verify(masterPublicKey, DeviceIdentity.registrationMessage(userId, deviceId, signingKey, encryptionKey), signature);
          if (attested) devices.add(PublicDevice(deviceId: deviceId, signingKey: signingKey, encryptionKey: encryptionKey, proto: proto));
        }
        final keys = UserKeys(userId: userId, masterPublicKey: masterPublicKey, devices: devices);
        _cache[userId] = keys;
        _fetchedAt[userId] = DateTime.now();
        return keys;
      } finally {
        unawaited(_inFlight.remove(userId));
      }
    }

    return await (_inFlight[userId] = fetch());
  }

  Future<PublicDevice?> device(String userId, String deviceId) async {
    final known = (await keysFor(userId)).device(deviceId);
    if (known != null) return known;
    return (await keysFor(userId, refresh: true)).device(deviceId);
  }

  Future<void> trustCurrentIdentity(String userId) async {
    final response = await _api.getJson('/api/auth/keys/$userId');
    final pins = await _pins();
    pins[userId] = response['master_public_key'] as String;
    await _savePins(pins);
    _cache.remove(userId);
  }
}
