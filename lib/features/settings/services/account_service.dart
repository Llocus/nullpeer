import '../../../core/api_client.dart';

class SessionInfo {
  const SessionInfo({required this.id, required this.createdAt, required this.lastUsedAt, required this.current});

  final String id;
  final DateTime createdAt;
  final DateTime lastUsedAt;
  final bool current;
}

class DeviceInfo {
  const DeviceInfo({required this.id, required this.name, required this.platform, required this.lastActiveAt, required this.online});

  final String id;
  final String name;
  final String platform;
  final DateTime lastActiveAt;
  final bool online;
}

class TwoFactorSetup {
  const TwoFactorSetup({required this.secret, required this.uri});

  final String secret;
  final String uri;
}

DateTime _seconds(Object? value) => DateTime.fromMillisecondsSinceEpoch(((value as num?) ?? 0).toInt() * 1000);

class AccountService {
  AccountService(this._api);

  final ApiClient _api;

  Future<List<SessionInfo>> sessions() async => [
    for (final item in ((await _api.get('/api/auth/sessions')) as List? ?? const []).cast<Map<String, dynamic>>())
      SessionInfo(
        id: item['id'] as String,
        createdAt: _seconds(item['created_at']),
        lastUsedAt: _seconds(item['last_used_at']),
        current: item['current'] == true,
      ),
  ];

  Future<void> revokeSession(String id) => _api.post('/api/auth/sessions/revoke', body: {'id': id});

  Future<List<DeviceInfo>> devices() async => [
    for (final item in ((await _api.get('/api/auth/devices')) as List? ?? const []).cast<Map<String, dynamic>>())
      DeviceInfo(
        id: item['device_id'] as String,
        name: item['name'] as String? ?? '',
        platform: item['platform'] as String? ?? '',
        lastActiveAt: _seconds(item['last_active_at']),
        online: item['online'] == true,
      ),
  ];

  Future<void> removeDevice(String id) => _api.post('/api/auth/devices/remove', body: {'device_id': id});

  Future<void> removeOtherDevices(String currentDeviceId) => _api.post('/api/auth/devices/remove-others', body: {'current_device_id': currentDeviceId});

  Future<bool> twoFactorEnabled() async => (await _api.getJson('/api/auth/two-factor'))['enabled'] == true;

  Future<TwoFactorSetup> setupTwoFactor() async {
    final response = await _api.postJson('/api/auth/two-factor/setup');
    return TwoFactorSetup(secret: response['secret'] as String, uri: response['otpauth_uri'] as String);
  }

  Future<List<String>> enableTwoFactor(String code) async =>
      ((await _api.postJson('/api/auth/two-factor/enable', body: {'code': code}))['recovery_codes'] as List).cast<String>();

  Future<void> disableTwoFactor(String authKey, String code) => _api.post('/api/auth/two-factor/disable', body: {'password': authKey, 'code': code});
}
