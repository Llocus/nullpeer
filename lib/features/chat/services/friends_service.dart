import '../../../core/api_client.dart';
import '../models/friend.dart';

class BlockedUser {
  const BlockedUser({required this.id, required this.handle, required this.uniqueName});

  final String id;
  final String handle;
  final String uniqueName;
}

class FriendsService {
  FriendsService(this._api);

  final ApiClient _api;

  Future<List<Friend>> list() async {
    final data = await _api.get('/api/social/friends');
    return [for (final item in (data as List? ?? const []).cast<Map<String, dynamic>>()) Friend.fromJson(item)];
  }

  Future<({bool connected, String userId})> request(String target) async {
    final response = await _api.postJson('/api/social/friends/request', body: {'target': target.trim()});
    return (connected: response['status'] == 'connected', userId: response['user_id'] as String? ?? '');
  }

  Future<void> setRequestNote(String userId, String sealedNote) => _api.post('/api/social/friends/note', body: {'user_id': userId, 'note': sealedNote});

  Future<void> accept(String userId) => _api.post('/api/social/friends/accept', body: {'user_id': userId});

  Future<void> remove(String userId) => _api.post('/api/social/friends/remove', body: {'user_id': userId});

  Future<void> block(String userId) => _api.post('/api/social/blocks', body: {'user_id': userId});

  Future<void> unblock(String userId) => _api.post('/api/social/blocks/remove', body: {'user_id': userId});

  Future<List<BlockedUser>> blocked() async {
    final data = await _api.get('/api/social/blocks');
    return [
      for (final item in (data as List? ?? const []).cast<Map<String, dynamic>>())
        BlockedUser(id: item['id'] as String, handle: item['handle'] as String, uniqueName: item['unique_name'] as String? ?? ''),
    ];
  }

  Future<String> requestMode() async => (await _api.getJson('/api/social/privacy'))['friend_request_mode'] as String? ?? 'approval';

  Future<void> setRequestMode(String mode) => _api.put('/api/social/privacy', body: {'friend_request_mode': mode});
}
