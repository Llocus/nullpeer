import 'dart:convert';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/i18n/translations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ApiClient', () {
    test('sends the bearer token and json bodies', () async {
      late http.Request seen;
      final api = ApiClient(
        'http://api.test',
        client: MockClient((request) async {
          seen = request;
          return http.Response('{"ok":true}', 200);
        }),
      )..setToken('secret');
      final response = await api.postJson('/api/auth/login', body: {'identifier': 'x'});
      expect(response['ok'], isTrue);
      expect(seen.headers['Authorization'], 'Bearer secret');
      expect(jsonDecode(seen.body), {'identifier': 'x'});
      expect(seen.url.toString(), 'http://api.test/api/auth/login');
    });

    test('tells the server which language the app is using', () async {
      SharedPreferences.setMockInitialValues({});
      final languages = <String?>[];
      final api = ApiClient(
        'http://api.test',
        client: MockClient((request) async {
          languages.add(request.headers['Accept-Language']);
          return http.Response('{"ok":true}', 200);
        }),
      );
      await I18n.instance.setPreference(AppLanguage.portuguese);
      await api.post('/api/auth/otp', body: {'email': 'a@b.test', 'action': 'register'});
      await I18n.instance.setPreference(AppLanguage.spanish);
      await api.post('/api/auth/otp', body: {'email': 'a@b.test', 'action': 'register'});
      await I18n.instance.setPreference(AppLanguage.auto);
      expect(languages, ['pt', 'es']);
    });

    test('maps error bodies and reports expired sessions', () async {
      var expired = 0;
      final api = ApiClient('http://api.test', client: MockClient((_) async => http.Response('{"error_code":"ERR_UNAUTHORIZED"}', 401)))
        ..setToken('t')
        ..onUnauthorized = () => expired++;
      await expectLater(api.get('/api/auth/me'), throwsA(isA<ApiException>().having((e) => e.errorCode, 'code', 'ERR_UNAUTHORIZED')));
      expect(expired, 1);
      final html = ApiClient('http://api.test', client: MockClient((_) async => http.Response('<html>', 502)));
      await expectLater(html.get('/x'), throwsA(isA<ApiException>().having((e) => e.errorCode, 'code', 'ERR_INTERNAL')));
    });

    test('maps transport failures to network errors', () async {
      final api = ApiClient('http://api.test', client: MockClient((_) async => throw http.ClientException('down')));
      await expectLater(api.get('/x'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', isTrue)));
    });
  });

  group('I18n', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('maps system locales with English as default', () {
      expect(I18n.detectSystemLanguage(const Locale('pt', 'BR')), 'pt');
      expect(I18n.detectSystemLanguage(const Locale('es', 'MX')), 'es');
      expect(I18n.detectSystemLanguage(const Locale('de')), 'en');
    });

    test('persists the chosen language', () async {
      await I18n.instance.setPreference(AppLanguage.spanish);
      expect(tx(en: 'a', pt: 'b', es: 'c'), 'c');
      expect((await SharedPreferences.getInstance()).getString('nullpeer.language'), 'spanish');
      await I18n.instance.setPreference(AppLanguage.portuguese);
      expect(txError('ERR_INVALID_CREDENTIALS'), 'ID ou chave de acesso inválida');
      expect(txError('ERR_DOES_NOT_EXIST'), txError('ERR_UNKNOWN'));
      await I18n.instance.setPreference(AppLanguage.auto);
    });

    test('every backend error code has a translation', () {
      const codes = [
        'ERR_INVALID_CREDENTIALS',
        'ERR_ACCOUNT_TEMPORARILY_LOCKED',
        'ERR_2FA_REQUIRED',
        'ERR_2FA_INVALID',
        'ERR_INVALID_OTP',
        'ERR_OTP_COOLDOWN',
        'ERR_UNAUTHORIZED_RESET',
        'ERR_USER_NOT_FOUND',
        'ERR_REQUEST_EXISTS',
        'ERR_CONNECTION_EXISTS',
        'ERR_USERNAME_TAKEN',
        'ERR_USERNAME_COOLDOWN',
        'ERR_INVITE_INVALID',
        'ERR_OWNER_CANNOT_LEAVE',
        'ERR_DEVICE_LIMIT_REACHED',
        'ERR_TOO_MANY_REQUESTS',
        'ERR_UPDATE_SIGNATURE',
        'ERR_UPDATE_INTEGRITY',
      ];
      for (final code in codes) {
        expect(hasErrorTranslation(code), isTrue, reason: code);
      }
    });
  });
}
