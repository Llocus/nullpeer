import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/preferences/app_preferences.dart';
import '../../core/preferences/preferences_provider.dart';
import '../../core/storage/json_store.dart';
import '../auth/providers/auth_providers.dart';
import 'profile.dart';
import 'profile_service.dart';

final ownProfileStoreProvider = Provider<JsonStore?>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  return userId == null ? null : EncryptedJsonStore('profile', userId);
});

class OwnProfileController extends Notifier<Profile> {
  ProfileService? _service;
  JsonStore? _store;
  bool _migrated = false;
  Future<void> _queue = Future.value();

  @override
  Profile build() {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session));
    final store = ref.watch(ownProfileStoreProvider);
    if (session == null || store == null) {
      _service = null;
      _store = null;
      return const Profile();
    }
    _store = store;
    _service = ProfileService(ref.read(apiClientProvider), session.masterPrivateKey);
    Future.microtask(load);
    return const Profile();
  }

  Future<void> _serial(Future<void> Function() task) => _queue = _queue.then((_) => task()).catchError((Object _) {});

  Future<void> load() => _serial(() async {
    final store = _store;
    final service = _service;
    if (store == null || service == null) return;
    final data = await store.load();
    _migrated = data['migrated'] == true;
    final local = Profile.fromJson(data['profile']);
    if (_store != store) return;
    if (local != null && local.updatedAt >= state.updatedAt) state = local;
    if (!_migrated) {
      try {
        final remote = await service.load();
        if (_store != store) return;
        if (remote.updatedAt > state.updatedAt) state = remote;
        _migrated = true;
        await _write(store);
        await service.clear();
      } on ApiException {
        return;
      }
    }
    await _remember();
  });

  Future<void> _write(JsonStore store) => store.save({'profile': state.toJson(), 'migrated': _migrated});

  Future<void> save(Profile profile) => _serial(() async {
    final store = _store;
    if (store == null) return;
    state = profile.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch);
    await _write(store);
    await _remember();
  });

  Future<void> merge(Profile profile) => _serial(() async {
    final store = _store;
    if (store == null || profile.updatedAt <= state.updatedAt) return;
    state = profile;
    await _write(store);
    await _remember();
  });

  Future<void> _remember() async {
    final session = ref.read(authControllerProvider).session;
    if (session == null) return;
    await ref
        .read(appPreferencesProvider)
        .rememberAccount(SavedAccount(loginId: session.loginId, handle: session.handle, displayName: state.displayName, photo: state.photo));
  }
}

final ownProfileProvider = NotifierProvider<OwnProfileController, Profile>(OwnProfileController.new);
