import 'dart:io';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/auth/services/auth_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FailingAuthService extends AuthService {
  FailingAuthService(this.error) : super(ApiClient('http://localhost:1'), SessionStore());

  final Exception error;

  @override
  Future<Session?> restoreSession() async => null;

  @override
  Future<Session> login(String identifier, String password, {String? totp}) async => throw error;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AuthState> loginWith(Exception error) async {
    final container = ProviderContainer(overrides: [authServiceProvider.overrideWithValue(FailingAuthService(error))]);
    addTearDown(container.dispose);
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    expect(await container.read(authControllerProvider.notifier).login('ABCD-EFGH-IJKL', 'password'), isFalse);
    return container.read(authControllerProvider);
  }

  test('an unexpected failure after the server accepts the password stops the spinner with a message', () async {
    for (final (error, code) in [
      (PlatformException(code: 'Libsecret error', message: 'no key store'), 'ERR_UNKNOWN'),
      (PlatformException(code: 'KeyringLocked', message: 'KeyringLocked'), 'ERR_KEYRING_LOCKED'),
      (const SocketException('offline'), 'ERR_UNKNOWN'),
    ]) {
      final state = await loginWith(error);
      expect((state.busy, state.status, state.error), (false, AuthStatus.signedOut, code));
    }
  });
}
