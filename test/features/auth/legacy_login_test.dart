import 'dart:convert';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/crypto/account_vault.dart';
import 'package:nullpeer/core/crypto/kdf.dart';
import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/features/auth/services/auth_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../crypto/legacy_account_test.dart' show oldAppVault;

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  test('signing in with a vault in the old format saves it again in the current one', () async {
    final master = base64Encode(List.generate(32, (index) => 31 - index));
    final oldParams = KdfParams(salt: base64Encode(List.filled(16, 5)), memory: 19456, iterations: 1);
    final old = await Kdf.derive('ana password', oldParams);
    final oldVault = await oldAppVault(old.vaultKey, master);
    Map<String, dynamic>? upgrade;
    final client = MockClient((request) async {
      final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
      switch (request.url.path) {
        case '/api/auth/kdf-params':
          return http.Response(jsonEncode(oldParams.toJson()), 200);
        case '/api/auth/login':
          if (body['password'] != old.authKey) return http.Response(jsonEncode({'error_code': 'ERR_INVALID_CREDENTIALS'}), 401);
          return http.Response(
            jsonEncode({
              'token': 'token-1',
              'encrypted_vault': oldVault,
              'kdf': oldParams.toJson(),
              'user': {'id': 'u-ana', 'login_id': 'ANA1-0000-0001', 'handle': 'ana#00001'},
            }),
            200,
          );
        case '/api/auth/change-password':
          upgrade = body;
          return http.Response(jsonEncode({'ok': true}), 200);
        default:
          return http.Response('{}', 200);
      }
    });
    final service = AuthService(ApiClient('http://old.test', client: client), SessionStore());
    final session = await service.login('ANA1-0000-0001', 'ana password');
    expect(session.masterPrivateKey, master);
    expect(upgrade, isNotNull);
    expect(upgrade!['current_password'], old.authKey);
    final params = KdfParams.fromJson((upgrade!['kdf'] as Map).cast<String, dynamic>());
    expect(params.salt, isNot(oldParams.salt));
    final upgraded = await Kdf.derive('ana password', params);
    expect(upgrade!['new_password'], upgraded.authKey);
    final reopened = await AccountVault.open(upgraded.vaultKey, upgrade!['encrypted_vault'] as String);
    expect(reopened.masterPrivateKey, master);
    expect(reopened.legacy, isFalse);
  });

  test('a current account signs in without being saved again', () async {
    final master = base64Encode(List.filled(32, 3));
    final params = KdfParams(salt: base64Encode(List.filled(16, 2)), memory: 19456, iterations: 1);
    final derived = await Kdf.derive('pw', params);
    final vault = await AccountVault.seal(derived.vaultKey, master);
    var upgraded = false;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/auth/kdf-params':
          return http.Response(jsonEncode(params.toJson()), 200);
        case '/api/auth/login':
          return http.Response(
            jsonEncode({
              'token': 't',
              'encrypted_vault': vault,
              'kdf': params.toJson(),
              'user': {'id': 'u', 'login_id': 'L', 'handle': 'h#1'},
            }),
            200,
          );
        case '/api/auth/change-password':
          upgraded = true;
          return http.Response('{}', 200);
        default:
          return http.Response('{}', 200);
      }
    });
    final session = await AuthService(ApiClient('http://new.test', client: client), SessionStore()).login('L', 'pw');
    expect(session.masterPrivateKey, master);
    expect(upgraded, isFalse);
  });
}
