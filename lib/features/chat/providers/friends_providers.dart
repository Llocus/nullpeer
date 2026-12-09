import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../auth/providers/auth_providers.dart';
import '../models/friend.dart';
import '../services/friends_service.dart';

final friendsServiceProvider = Provider<FriendsService>((ref) => FriendsService(ref.watch(apiClientProvider)));

class FriendsState {
  const FriendsState({this.friends = const [], this.loading = false, this.error});

  final List<Friend> friends;
  final bool loading;
  final String? error;

  List<Friend> get accepted => friends.where((friend) => friend.accepted).toList(growable: false);

  List<Friend> get pending => friends.where((friend) => friend.pending).toList(growable: false);

  List<Friend> get incoming => friends.where((friend) => friend.pending && friend.incoming).toList(growable: false);

  Friend? byId(String id) => friends.where((friend) => friend.id == id).firstOrNull;
}

class FriendsController extends Notifier<FriendsState> {
  FriendsService get _service => ref.read(friendsServiceProvider);

  @override
  FriendsState build() {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
    if (session == null) return const FriendsState();
    Future.microtask(load);
    return const FriendsState(loading: true);
  }

  Future<void> load() async {
    state = FriendsState(friends: state.friends, loading: true);
    try {
      state = FriendsState(friends: await _service.list());
    } on ApiException catch (error) {
      state = FriendsState(friends: state.friends, error: error.errorCode);
    }
  }

  Future<String?> _mutate(Future<void> Function() action) async {
    try {
      await action();
      await load();
      return null;
    } on ApiException catch (error) {
      return error.errorCode;
    }
  }

  Future<({String? error, bool connected})> request(String target, {Future<String?> Function(String userId)? sealNote}) async {
    try {
      final result = await _service.request(target);
      final sealed = result.connected || sealNote == null || result.userId.isEmpty ? null : await sealNote(result.userId);
      if (sealed != null) await _service.setRequestNote(result.userId, sealed);
      await load();
      return (error: null, connected: result.connected);
    } on ApiException catch (error) {
      return (error: error.errorCode, connected: false);
    }
  }

  Future<String?> accept(String userId) => _mutate(() => _service.accept(userId));

  Future<String?> remove(String userId) => _mutate(() => _service.remove(userId));

  Future<String?> block(String userId) => _mutate(() => _service.block(userId));
}

final friendsProvider = NotifierProvider<FriendsController, FriendsState>(FriendsController.new);
