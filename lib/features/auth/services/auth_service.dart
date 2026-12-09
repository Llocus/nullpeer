import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../../core/api_client.dart';
import '../../../core/crypto/account_vault.dart';
import '../../../core/crypto/aead.dart';
import '../../../core/crypto/identity.dart';
import '../../../core/crypto/kdf.dart';
import '../../../core/crypto/master_key.dart';
import '../../../core/session/session_store.dart';

class RegisterResult {
  const RegisterResult({required this.session, required this.recoveryCode});

  final Session session;
  final String recoveryCode;
}

class ResetResult {
  const ResetResult({required this.session, this.newRecoveryCode});

  final Session session;
  final String? newRecoveryCode;
}

class UniqueNameStatus {
  const UniqueNameStatus({required this.name, required this.changeAvailableAt});

  final String name;
  final DateTime? changeAvailableAt;

  bool get canChange => changeAvailableAt == null || changeAvailableAt!.isBefore(DateTime.now());
}

class AuthService {
  AuthService(this._api, this._store);

  final ApiClient _api;
  final SessionStore _store;

  Future<RegisterResult> register(String username, String password, {String? email, String? otp}) async {
    final master = MasterKey.generate();
    final params = KdfParams.generate();
    final derived = await Kdf.derive(password, params);
    final vault = jsonEncode({AccountVault.field: master.privateKey});
    final recoveryCode = Kdf.generateRecoveryCode();
    final registered = await _api.postJson(
      '/api/auth/register',
      body: {
        'username': username,
        'password': derived.authKey,
        'master_public_key': await master.publicKey(),
        'encrypted_vault': await Aead.sealText(derived.vaultKey, vault),
        'recovery_vault': await Aead.sealText(await Kdf.recoveryKey(recoveryCode), vault),
        'kdf': params.toJson(),
        if (email != null && email.isNotEmpty) 'email': email.trim(),
        if (otp != null && otp.isNotEmpty) 'otp': otp.trim(),
      },
    );
    final loginId = registered['login_id'] as String;
    await _store.saveRecoveryCode(loginId, recoveryCode);
    final session = await _authenticate(loginId, derived);
    return RegisterResult(session: session, recoveryCode: recoveryCode);
  }

  Future<Session> login(String identifier, String password, {String? totp}) async {
    final params = KdfParams.fromJson(await _api.postJson('/api/auth/kdf-params', body: {'identifier': identifier.trim()}));
    return _authenticate(identifier.trim(), await Kdf.derive(password, params), totp: totp, password: password);
  }

  Future<Session> _authenticate(String identifier, DerivedKeys derived, {String? totp, String? password}) async {
    final response = await _api.postJson(
      '/api/auth/login',
      body: {'identifier': identifier, 'password': derived.authKey, if (totp != null && totp.isNotEmpty) 'totp': totp.trim()},
    );
    final vault = await AccountVault.open(derived.vaultKey, response['encrypted_vault'] as String);
    final user = (response['user'] as Map).cast<String, dynamic>();
    final session = Session(
      token: response['token'] as String,
      userId: user['id'] as String,
      loginId: user['login_id'] as String,
      handle: user['handle'] as String,
      displayName: user['display_name'] as String? ?? '',
      email: user['email'] as String? ?? '',
      uniqueName: user['unique_name'] as String? ?? '',
      masterPrivateKey: vault.masterPrivateKey,
    );
    _api.setToken(session.token);
    if (vault.legacy && password != null) await _upgrade(session, derived, password);
    await _store.saveSession(session);
    await _registerDevice(session, force: true);
    return session;
  }

  Future<void> _upgrade(Session session, DerivedKeys current, String password) async {
    final params = KdfParams.generate();
    final derived = await Kdf.derive(password, params);
    await _api.post(
      '/api/auth/change-password',
      body: {
        'current_password': current.authKey,
        'new_password': derived.authKey,
        'encrypted_vault': await AccountVault.seal(derived.vaultKey, session.masterPrivateKey),
        'kdf': params.toJson(),
      },
    );
  }

  final Set<String> _registeredInSession = {};

  Future<void> _registerDevice(Session session, {bool force = false}) async {
    final identity = await _store.identityFor(session);
    final sessionKey = '${session.userId}:${identity.deviceId}';
    if (!force && _registeredInSession.contains(sessionKey)) return;
    final signingKey = await identity.signingPublicKey();
    final encryptionKey = await identity.encryptionPublicKey();
    final master = MasterKey.fromBase64(session.masterPrivateKey);
    await _api.post(
      '/api/auth/devices',
      body: {
        'device_id': identity.deviceId,
        'hardware_id': await _store.hardwareId(),
        'signing_key': signingKey,
        'encryption_key': encryptionKey,
        'signature': await master.sign(
          DeviceIdentity.protocolRegistrationMessage(session.userId, identity.deviceId, signingKey, encryptionKey, DeviceIdentity.protocol),
        ),
        'platform': '',
        'protocol': DeviceIdentity.protocol,
      },
    );
    _registeredInSession.add(sessionKey);
  }

  Future<void> requestOtp(String email, {required String action}) => _api.post('/api/auth/otp', body: {'email': email.trim(), 'action': action});

  Future<ResetResult> resetWithRecoveryCode(String identifier, String newPassword, String recoveryCode, {String? totp}) async {
    final stored = await _api.getJson('/api/auth/recovery-vault', query: {'identifier': identifier.trim()});
    final recoveryVault = stored['recovery_vault'] as String;
    final String masterPrivateKey;
    try {
      masterPrivateKey = (await AccountVault.open(await Kdf.recoveryKey(recoveryCode), recoveryVault)).masterPrivateKey;
    } on SecretBoxAuthenticationError {
      throw const ApiException(401, 'ERR_INVALID_RECOVERY_CODE');
    } on FormatException {
      throw const ApiException(401, 'ERR_INVALID_RECOVERY_CODE');
    }
    final master = MasterKey.fromBase64(masterPrivateKey);
    final params = KdfParams.generate();
    final derived = await Kdf.derive(newPassword, params);
    final encryptedVault = await AccountVault.seal(derived.vaultKey, master.privateKey);
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _api.post(
      '/api/auth/reset-password',
      body: {
        'identifier': identifier.trim(),
        'new_password': derived.authKey,
        'encrypted_vault': encryptedVault,
        'recovery_vault': recoveryVault,
        'kdf': params.toJson(),
        'timestamp': timestamp,
        'signature': await master.sign('nullpeer-reset-v1|$timestamp|${derived.authKey}|$encryptedVault|$recoveryVault'),
        if (totp != null && totp.isNotEmpty) 'totp': totp.trim(),
      },
    );
    return ResetResult(session: await _authenticate(identifier.trim(), derived, totp: totp));
  }

  Future<ResetResult> resetWithEmail(String email, String newPassword, String otp, {String? totp}) async {
    final master = MasterKey.generate();
    final params = KdfParams.generate();
    final derived = await Kdf.derive(newPassword, params);
    final vault = jsonEncode({AccountVault.field: master.privateKey});
    final recoveryCode = Kdf.generateRecoveryCode();
    await _api.post(
      '/api/auth/reset-password',
      body: {
        'identifier': email.trim(),
        'new_password': derived.authKey,
        'encrypted_vault': await Aead.sealText(derived.vaultKey, vault),
        'recovery_vault': await Aead.sealText(await Kdf.recoveryKey(recoveryCode), vault),
        'kdf': params.toJson(),
        'otp': otp.trim(),
        'master_public_key': await master.publicKey(),
        if (totp != null && totp.isNotEmpty) 'totp': totp.trim(),
      },
    );
    final session = await _authenticate(email.trim(), derived, totp: totp);
    await _store.saveRecoveryCode(session.loginId, recoveryCode);
    return ResetResult(session: session, newRecoveryCode: recoveryCode);
  }

  Future<String> authKey(String identifier, String password) async {
    final params = KdfParams.fromJson(await _api.postJson('/api/auth/kdf-params', body: {'identifier': identifier}));
    return (await Kdf.derive(password, params)).authKey;
  }

  Future<Session> changePassword(Session session, String currentPassword, String newPassword) async {
    final currentKey = await authKey(session.loginId, currentPassword);
    final params = KdfParams.generate();
    final derived = await Kdf.derive(newPassword, params);
    await _api.post(
      '/api/auth/change-password',
      body: {
        'current_password': currentKey,
        'new_password': derived.authKey,
        'encrypted_vault': await AccountVault.seal(derived.vaultKey, session.masterPrivateKey),
        'kdf': params.toJson(),
      },
    );
    return session;
  }

  Future<Session> refresh(Session session) async {
    _api.setToken(session.token);
    final response = await _api.postJson('/api/auth/token/refresh');
    final refreshed = session.copyWith(token: response['token'] as String);
    _api.setToken(refreshed.token);
    await _store.saveSession(refreshed);
    await _registerDevice(refreshed);
    return refreshed;
  }

  Future<void> logout() async {
    try {
      await _api.post('/api/auth/logout');
    } on ApiException {
      _api.setToken(null);
    }
    await _store.clearSession();
    _registeredInSession.clear();
    _api.setToken(null);
  }

  Future<void> revoke(String token) async {
    try {
      await _api.request('POST', '/api/auth/logout', body: const {}, bearer: token);
    } on ApiException {
      return;
    }
  }

  Future<Session?> restoreSession() => _store.loadSession();

  Future<bool> loginByHandleEnabled() async => (await _api.getJson('/api/auth/login-by-handle'))['enabled'] == true;

  Future<void> setLoginByHandle(bool enabled) => _api.put('/api/auth/login-by-handle', body: {'enabled': enabled});

  Future<UniqueNameStatus> uniqueName() async {
    final response = await _api.getJson('/api/social/unique-name');
    final availableAt = (response['change_available_at'] as num?)?.toInt() ?? 0;
    return UniqueNameStatus(
      name: response['unique_name'] as String? ?? '',
      changeAvailableAt: availableAt == 0 ? null : DateTime.fromMillisecondsSinceEpoch(availableAt * 1000),
    );
  }

  Future<String?> checkUniqueName(String name) async {
    final response = await _api.getJson('/api/social/unique-name/check', query: {'name': name});
    return response['available'] == true ? null : response['error_code'] as String? ?? 'ERR_USERNAME_INVALID';
  }

  Future<String> setUniqueName(String name) async =>
      (await _api.putJson('/api/social/unique-name', body: {'unique_name': name}))['unique_name'] as String? ?? '';

  Future<void> requestEmailOtp(String email) => _api.post('/api/auth/otp', body: {'email': email.trim().toLowerCase(), 'action': 'email_change'});

  Future<String> updateEmail({required String newEmail, required String otp}) async {
    final response = await _api.postJson('/api/auth/email', body: {'email': newEmail.trim().toLowerCase(), 'otp': otp.trim()});
    final updatedEmail = response['email'] as String? ?? newEmail.trim().toLowerCase();
    final current = await _store.loadSession();
    if (current != null) {
      await _store.saveSession(current.copyWith(email: updatedEmail));
    }
    return updatedEmail;
  }
}
