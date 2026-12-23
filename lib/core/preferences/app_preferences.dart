import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SavedAccount {
  const SavedAccount({required this.loginId, required this.handle, this.displayName = '', this.photo = ''});

  final String loginId;
  final String handle;
  final String displayName;
  final String photo;

  String get label => displayName.isNotEmpty ? displayName : handle;

  Map<String, dynamic> toJson() => {'login_id': loginId, 'handle': handle, 'display_name': displayName, 'photo': photo};

  static SavedAccount? fromJson(Object? json) {
    if (json is! Map) return null;
    final loginId = json['login_id'];
    final handle = json['handle'];
    if (loginId is! String || handle is! String) return null;
    return SavedAccount(loginId: loginId, handle: handle, displayName: json['display_name'] as String? ?? '', photo: json['photo'] as String? ?? '');
  }
}

class AppPreferences {
  AppPreferences(this._preferences);

  final SharedPreferences _preferences;

  static Future<AppPreferences> load() async => AppPreferences(await SharedPreferences.getInstance());

  static const _accountsKey = 'nullpeer.accounts';

  String _userKey(String userId, String name) => 'nullpeer.user.$userId.$name';

  bool readReceipts(String userId) => _preferences.getBool(_userKey(userId, 'read_receipts')) ?? true;

  Future<void> setReadReceipts(String userId, bool value) => _preferences.setBool(_userKey(userId, 'read_receipts'), value);

  bool googleEmojiMix(String userId) => _preferences.getBool(_userKey(userId, 'google_emoji_mix')) ?? true;

  Future<void> setGoogleEmojiMix(String userId, bool value) => _preferences.setBool(_userKey(userId, 'google_emoji_mix'), value);

  bool sendWithEnter(String userId) => _preferences.getBool(_userKey(userId, 'send_with_enter')) ?? true;

  Future<void> setSendWithEnter(String userId, bool value) => _preferences.setBool(_userKey(userId, 'send_with_enter'), value);

  bool notifications(String userId) => _preferences.getBool(_userKey(userId, 'notifications')) ?? true;

  Future<void> setNotifications(String userId, bool value) => _preferences.setBool(_userKey(userId, 'notifications'), value);

  bool messageSound(String userId) => _preferences.getBool(_userKey(userId, 'message_sound')) ?? true;

  Future<void> setMessageSound(String userId, bool value) => _preferences.setBool(_userKey(userId, 'message_sound'), value);

  bool callRingtone(String userId) => _preferences.getBool(_userKey(userId, 'call_ringtone')) ?? true;

  Future<void> setCallRingtone(String userId, bool value) => _preferences.setBool(_userKey(userId, 'call_ringtone'), value);

  bool microphoneOff(String userId) => _preferences.getBool(_userKey(userId, 'microphone_off')) ?? false;

  Future<void> setMicrophoneOff(String userId, bool value) => _preferences.setBool(_userKey(userId, 'microphone_off'), value);

  bool audioDeafened(String userId) => _preferences.getBool(_userKey(userId, 'audio_deafened')) ?? false;

  Future<void> setAudioDeafened(String userId, bool value) => _preferences.setBool(_userKey(userId, 'audio_deafened'), value);

  String transcriptionModel(String userId) => _preferences.getString(_userKey(userId, 'transcription_model')) ?? '';

  Future<void> setTranscriptionModel(String userId, String value) => _preferences.setString(_userKey(userId, 'transcription_model'), value);

  String transcriptionLanguage(String userId) => _preferences.getString(_userKey(userId, 'transcription_language')) ?? 'auto';

  Future<void> setTranscriptionLanguage(String userId, String value) => _preferences.setString(_userKey(userId, 'transcription_language'), value);

  bool transcribeOnSend(String userId) => _preferences.getBool(_userKey(userId, 'transcribe_on_send')) ?? false;

  Future<void> setTranscribeOnSend(String userId, bool value) => _preferences.setBool(_userKey(userId, 'transcribe_on_send'), value);

  bool backgroundConnection(String userId) => _preferences.getBool(_userKey(userId, 'background_connection')) ?? true;

  Future<void> setBackgroundConnection(String userId, bool value) => _preferences.setBool(_userKey(userId, 'background_connection'), value);

  bool quietWhenBusy(String userId) => _preferences.getBool(_userKey(userId, 'quiet_when_busy')) ?? true;

  Future<void> setQuietWhenBusy(String userId, bool value) => _preferences.setBool(_userKey(userId, 'quiet_when_busy'), value);

  NotificationDetail notificationDetail(String userId) =>
      NotificationDetail.values.asNameMap()[_preferences.getString(_userKey(userId, 'notification_detail'))] ?? NotificationDetail.full;

  Future<void> setNotificationDetail(String userId, NotificationDetail value) => _preferences.setString(_userKey(userId, 'notification_detail'), value.name);

  int mediaLimitMb(String userId) => _preferences.getInt(_userKey(userId, 'media_limit_mb')) ?? 0;

  Future<void> setMediaLimitMb(String userId, int value) => _preferences.setInt(_userKey(userId, 'media_limit_mb'), value);

  String autoDownloadMode(String userId) => _preferences.getString(_userKey(userId, 'auto_download_mode')) ?? 'never';

  Future<void> setAutoDownloadMode(String userId, String value) => _preferences.setString(_userKey(userId, 'auto_download_mode'), value);

  List<String> autoDownloadCategories(String userId) => _preferences.getStringList(_userKey(userId, 'auto_download_categories')) ?? const [];

  Future<void> setAutoDownloadCategories(String userId, List<String> value) => _preferences.setStringList(_userKey(userId, 'auto_download_categories'), value);

  bool autoDownloadOnMobileData(String userId) => _preferences.getBool(_userKey(userId, 'auto_download_mobile_data')) ?? false;

  Future<void> setAutoDownloadOnMobileData(String userId, bool value) => _preferences.setBool(_userKey(userId, 'auto_download_mobile_data'), value);

  bool saveToGallery(String userId) => _preferences.getBool(_userKey(userId, 'save_to_gallery')) ?? true;

  Future<void> setSaveToGallery(String userId, bool value) => _preferences.setBool(_userKey(userId, 'save_to_gallery'), value);

  int autoDownloadLimitMb(String userId) => _preferences.getInt(_userKey(userId, 'auto_download_limit_mb')) ?? 15;

  Future<void> setAutoDownloadLimitMb(String userId, int value) => _preferences.setInt(_userKey(userId, 'auto_download_limit_mb'), value);

  String mediaTransferLevel(String userId) => _preferences.getString(_userKey(userId, 'media_transfer_level')) ?? 'max';

  Future<void> setMediaTransferLevel(String userId, String value) => _preferences.setString(_userKey(userId, 'media_transfer_level'), value);

  String mediaSendQuality(String userId) => _preferences.getString(_userKey(userId, 'media_send_quality')) ?? 'compact';

  Future<void> setMediaSendQuality(String userId, String value) => _preferences.setString(_userKey(userId, 'media_send_quality'), value);

  String expressiveTab(String userId) => _preferences.getString(_userKey(userId, 'expressive_tab')) ?? '';

  Future<void> setExpressiveTab(String userId, String value) => _preferences.setString(_userKey(userId, 'expressive_tab'), value);

  int downloadsSimultaneous(String userId) => _preferences.getInt(_userKey(userId, 'downloads_simultaneous')) ?? 1;

  Future<void> setDownloadsSimultaneous(String userId, int value) => _preferences.setInt(_userKey(userId, 'downloads_simultaneous'), value);

  int mediaMaxAgeDays(String userId) => _preferences.getInt(_userKey(userId, 'media_max_age_days')) ?? 0;

  Future<void> setMediaMaxAgeDays(String userId, int value) => _preferences.setInt(_userKey(userId, 'media_max_age_days'), value);

  int messageMaxAgeDays(String userId) => _preferences.getInt(_userKey(userId, 'message_max_age_days')) ?? 0;

  Future<void> setMessageMaxAgeDays(String userId, int value) => _preferences.setInt(_userKey(userId, 'message_max_age_days'), value);

  String presence(String userId) => _preferences.getString(_userKey(userId, 'presence')) ?? 'online';

  Future<void> setPresence(String userId, String value) => _preferences.setString(_userKey(userId, 'presence'), value);

  List<String> serverOrder(String userId) => _preferences.getStringList(_userKey(userId, 'server_order')) ?? const [];

  Future<void> setServerOrder(String userId, List<String> order) => _preferences.setStringList(_userKey(userId, 'server_order'), order);

  bool serverMuted(String userId, String serverId) => _preferences.getBool(_userKey(userId, 'server_muted.$serverId')) ?? false;

  Future<void> setServerMuted(String userId, String serverId, bool muted) => _preferences.setBool(_userKey(userId, 'server_muted.$serverId'), muted);

  bool channelMuted(String userId, String serverId, String channelId) => _preferences.getBool(_userKey(userId, 'channel_muted.$serverId.$channelId')) ?? false;

  Future<void> setChannelMuted(String userId, String serverId, String channelId, bool muted) =>
      _preferences.setBool(_userKey(userId, 'channel_muted.$serverId.$channelId'), muted);

  bool serverUseAccountProfile(String userId, String serverId) => _preferences.getBool(_userKey(userId, 'server_sync_profile.$serverId')) ?? false;

  Future<void> setServerUseAccountProfile(String userId, String serverId, bool sync) =>
      _preferences.setBool(_userKey(userId, 'server_sync_profile.$serverId'), sync);

  bool serverUseAccountPhoto(String userId, String serverId) => _preferences.getBool(_userKey(userId, 'server_sync_photo.$serverId')) ?? false;

  Future<void> setServerUseAccountPhoto(String userId, String serverId, bool sync) =>
      _preferences.setBool(_userKey(userId, 'server_sync_photo.$serverId'), sync);

  int get callPermissionsAskedAt => _preferences.getInt('nullpeer.call_permissions_asked_at') ?? 0;

  Future<void> setCallPermissionsAskedAt(int at) => _preferences.setInt('nullpeer.call_permissions_asked_at', at);

  String get mediaFolder => _preferences.getString('nullpeer.media_folder') ?? '';

  Future<void> setMediaFolder(String path) =>
      path.isEmpty ? _preferences.remove('nullpeer.media_folder').then((_) {}) : _preferences.setString('nullpeer.media_folder', path);

  bool get initialPermissionsSeen => _preferences.getBool('nullpeer.initial_permissions_seen') ?? false;

  Future<void> setInitialPermissionsSeen(bool seen) => _preferences.setBool('nullpeer.initial_permissions_seen', seen);

  String? get accentColor => _preferences.getString('nullpeer.accent_color');

  Future<void> setAccentColor(String value) => _preferences.setString('nullpeer.accent_color', value);

  String? get themeSettings => _preferences.getString('nullpeer.theme');

  Future<void> setThemeSettings(String value) => _preferences.setString('nullpeer.theme', value);

  String? get messageSpacing => _preferences.getString('nullpeer.message_spacing');

  Future<void> setMessageSpacing(String value) => _preferences.setString('nullpeer.message_spacing', value);

  String? peerVolumes(String userId) => _preferences.getString(_userKey(userId, 'peer_volumes'));

  Future<void> setPeerVolumes(String userId, String value) => _preferences.setString(_userKey(userId, 'peer_volumes'), value);

  String? get mediaSettings => _preferences.getString('nullpeer.media_settings');

  Future<void> setMediaSettings(String value) => _preferences.setString('nullpeer.media_settings', value);

  double panelWidth(String id, double fallback) => _preferences.getDouble('nullpeer.panel.$id') ?? fallback;

  Future<void> setPanelWidth(String id, double value) => _preferences.setDouble('nullpeer.panel.$id', value);

  List<SavedAccount> accounts() {
    final raw = _preferences.getString(_accountsKey);
    if (raw == null) return const [];
    try {
      return [for (final item in jsonDecode(raw) as List) ?SavedAccount.fromJson(item)];
    } on FormatException {
      return const [];
    }
  }

  Future<void> rememberAccount(SavedAccount account) async {
    final list = [account, ...accounts().where((existing) => existing.loginId != account.loginId)];
    await _preferences.setString(_accountsKey, jsonEncode([for (final item in list.take(8)) item.toJson()]));
  }

  Future<void> forgetAccount(String loginId) async {
    final list = accounts().where((existing) => existing.loginId != loginId);
    await _preferences.setString(_accountsKey, jsonEncode([for (final item in list) item.toJson()]));
  }
}

enum NotificationDetail { full, sender, hidden }
