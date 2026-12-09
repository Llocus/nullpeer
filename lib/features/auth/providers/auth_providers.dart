import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../../core/session/session_store.dart';
import '../services/auth_service.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(appConfig.baseUrl));

final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref.watch(apiClientProvider), ref.watch(sessionStoreProvider)));

enum AuthStatus { bootstrapping, signedOut, signedIn }

class AuthState {
  const AuthState({required this.status, this.session, this.error, this.busy = false});

  final AuthStatus status;
  final Session? session;
  final String? error;
  final bool busy;

  bool get isSignedIn => status == AuthStatus.signedIn && session != null;

  AuthState copyWith({AuthStatus? status, Session? session, String? error, bool? busy}) =>
      AuthState(status: status ?? this.status, session: session ?? this.session, error: error, busy: busy ?? false);
}

class AuthController extends Notifier<AuthState> {
  AuthService get _service => ref.read(authServiceProvider);

  @override
  AuthState build() {
    ref.read(apiClientProvider).onUnauthorized = _expire;
    _bootstrap();
    return const AuthState(status: AuthStatus.bootstrapping);
  }

  Future<void> _bootstrap() async {
    final stored = await _service.restoreSession();
    if (stored == null) {
      state = const AuthState(status: AuthStatus.signedOut);
      return;
    }
    try {
      state = AuthState(status: AuthStatus.signedIn, session: await _service.refresh(stored));
    } on ApiException catch (error) {
      if (error.isNetwork) {
        state = AuthState(status: AuthStatus.signedIn, session: stored);
      } else {
        await _service.logout();
        state = const AuthState(status: AuthStatus.signedOut);
      }
    }
  }

  void _expire() {
    if (state.status != AuthStatus.signedIn) return;
    _service.logout();
    state = const AuthState(status: AuthStatus.signedOut, error: 'ERR_SESSION_EXPIRED');
  }

  Future<T?> _run<T>(Future<T> Function() action, {required AuthStatus failureStatus}) async {
    state = state.copyWith(busy: true);
    try {
      return await action();
    } on ApiException catch (error) {
      state = AuthState(status: failureStatus, session: state.session, error: error.errorCode);
    } on StateError {
      state = AuthState(status: failureStatus, session: state.session, error: 'ERR_UNKNOWN');
    } on FormatException {
      state = AuthState(status: failureStatus, session: state.session, error: 'ERR_UNKNOWN');
    } on PlatformException catch (error) {
      state = AuthState(status: failureStatus, session: state.session, error: error.code == 'KeyringLocked' ? 'ERR_KEYRING_LOCKED' : 'ERR_UNKNOWN');
    } on Exception {
      state = AuthState(status: failureStatus, session: state.session, error: 'ERR_UNKNOWN');
    }
    return null;
  }

  Future<bool> login(String identifier, String password, {String? totp}) async {
    final session = await _run(() => _service.login(identifier, password, totp: totp), failureStatus: AuthStatus.signedOut);
    if (session == null) return false;
    state = AuthState(status: AuthStatus.signedIn, session: session);
    return true;
  }

  Future<RegisterResult?> register(String username, String password, {String? email, String? otp}) async {
    final result = await _run(
      () => _service.register(username, password, email: email, otp: otp),
      failureStatus: AuthStatus.signedOut,
    );
    if (result != null) state = const AuthState(status: AuthStatus.signedOut);
    return result;
  }

  Future<bool> switchAccount(String loginId, String password, {String? totp}) async {
    final previous = state.session;
    if (previous == null) return false;
    final api = ref.read(apiClientProvider)..setToken(null);
    try {
      final session = await _service.login(loginId, password, totp: totp);
      if (previous.userId != session.userId) await _service.revoke(previous.token);
      state = AuthState(status: AuthStatus.signedIn, session: session);
      return true;
    } on Exception catch (error) {
      api.setToken(previous.token);
      state = AuthState(status: AuthStatus.signedIn, session: previous, error: error is ApiException ? error.errorCode : 'ERR_UNKNOWN');
      return false;
    }
  }

  void completeSignIn(Session session) => state = AuthState(status: AuthStatus.signedIn, session: session);

  Future<bool> requestOtp(String email, {required String action}) async {
    final sent = await _run(() async {
      await _service.requestOtp(email, action: action);
      return true;
    }, failureStatus: AuthStatus.signedOut);
    if (sent == true) state = const AuthState(status: AuthStatus.signedOut);
    return sent == true;
  }

  Future<ResetResult?> resetWithRecoveryCode(String identifier, String newPassword, String recoveryCode, {String? totp}) =>
      _completeReset(() => _service.resetWithRecoveryCode(identifier, newPassword, recoveryCode, totp: totp));

  Future<ResetResult?> resetWithEmail(String email, String newPassword, String otp, {String? totp}) =>
      _completeReset(() => _service.resetWithEmail(email, newPassword, otp, totp: totp));

  Future<ResetResult?> _completeReset(Future<ResetResult> Function() action) async {
    final result = await _run(action, failureStatus: AuthStatus.signedOut);
    if (result != null) state = const AuthState(status: AuthStatus.signedOut);
    return result;
  }

  Future<bool> changePassword(String currentPassword, String newPassword) async {
    final session = state.session;
    if (session == null) return false;
    final updated = await _run(() => _service.changePassword(session, currentPassword, newPassword), failureStatus: AuthStatus.signedIn);
    if (updated == null) return false;
    state = AuthState(status: AuthStatus.signedIn, session: updated);
    return true;
  }

  Future<bool> requestEmailOtp(String email) async {
    final result = await _run(() async {
      await _service.requestEmailOtp(email);
      return true;
    }, failureStatus: state.status);
    return result == true;
  }

  Future<String?> updateEmail({required String newEmail, required String otp}) async {
    final email = await _run(
      () => _service.updateEmail(newEmail: newEmail, otp: otp),
      failureStatus: state.status,
    );
    if (email != null && state.session != null) {
      state = AuthState(
        status: AuthStatus.signedIn,
        session: state.session!.copyWith(email: email),
      );
    }
    return email;
  }

  void updateSession(Session session) {
    if (state.isSignedIn) state = AuthState(status: AuthStatus.signedIn, session: session);
  }

  Future<void> logout() async {
    await _service.logout();
    state = const AuthState(status: AuthStatus.signedOut);
  }

  void clearError() {
    if (state.error != null) state = state.copyWith(status: state.status);
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);
