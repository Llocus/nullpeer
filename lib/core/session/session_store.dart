import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../crypto/identity.dart';
import '../storage/device_secret_storage.dart';

class Session {
  const Session({
    required this.token,
    required this.userId,
    required this.loginId,
    required this.handle,
    required this.displayName,
    required this.masterPrivateKey,
    this.email = '',
    this.uniqueName = '',
  });

  final String token;
  final String userId;
  final String loginId;
  final String handle;
  final String displayName;
  final String masterPrivateKey;
  final String email;
  final String uniqueName;

  Session copyWith({String? token, String? displayName, String? uniqueName, String? email}) => Session(
    token: token ?? this.token,
    userId: userId,
    loginId: loginId,
    handle: handle,
    displayName: displayName ?? this.displayName,
    masterPrivateKey: masterPrivateKey,
    email: email ?? this.email,
    uniqueName: uniqueName ?? this.uniqueName,
  );

  Map<String, dynamic> toJson() => {
    'token': token,
    'user_id': userId,
    'login_id': loginId,
    'handle': handle,
    'display_name': displayName,
    'master_private_key': masterPrivateKey,
    'email': email,
    'unique_name': uniqueName,
  };

  factory Session.fromJson(Map<String, dynamic> json) => Session(
    token: json['token'] as String? ?? '',
    userId: json['user_id'] as String? ?? '',
    loginId: json['login_id'] as String? ?? '',
    handle: json['handle'] as String? ?? '',
    displayName: json['display_name'] as String? ?? '',
    masterPrivateKey: json['master_private_key'] as String? ?? '',
    email: json['email'] as String? ?? '',
    uniqueName: json['unique_name'] as String? ?? '',
  );

  bool get isValid => token.isNotEmpty && userId.isNotEmpty && masterPrivateKey.isNotEmpty;
}

class SessionStore {
  SessionStore({FlutterSecureStorage? storage}) : _storage = storage ?? const DeviceSecretStorage();

  final FlutterSecureStorage _storage;

  static const _sessionKey = 'nullpeer.session';
  static const _hardwareKey = 'nullpeer.hardware_id';
  static const _recoveryPrefix = 'nullpeer.recovery.';

  Future<void> saveSession(Session session) => _storage.write(key: _sessionKey, value: jsonEncode(session.toJson()));

  Future<Session?> loadSession() async {
    final String? raw;
    try {
      raw = await _storage.read(key: _sessionKey);
    } on PlatformException {
      return null;
    }
    if (raw == null || raw.isEmpty) return null;
    try {
      final session = Session.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
      return session.isValid ? session : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> clearSession() => _storage.delete(key: _sessionKey);

  Future<String> hardwareId() async {
    final existing = await _storage.read(key: _hardwareKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final suffix = List<int>.generate(16, (_) => random.nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final created = '${platformPrefix()}_$suffix';
    await _storage.write(key: _hardwareKey, value: created);
    return created;
  }

  static String platformPrefix() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'and',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.linux => 'lin',
      TargetPlatform.windows => 'win',
      TargetPlatform.macOS => 'mac',
      TargetPlatform.fuchsia => 'web',
    };
  }

  Future<void> saveRecoveryCode(String loginId, String code) => _storage.write(key: '$_recoveryPrefix${loginId.toLowerCase()}', value: code);

  Future<String?> loadRecoveryCode(String loginId) => _storage.read(key: '$_recoveryPrefix${loginId.toLowerCase()}');

  Future<DeviceIdentity> identityFor(Session session) async =>
      DeviceIdentity.create(userId: session.userId, masterPrivateKey: session.masterPrivateKey, hardwareId: await hardwareId());
}
