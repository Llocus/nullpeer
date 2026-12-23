import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/temporary_file.dart';
import '../../../core/files/phone_gallery.dart';
import '../../../core/platform/desktop_window.dart';
import '../../../core/api_client.dart';
import '../../../core/app_navigator.dart';
import '../../../core/accessibility/accessibility_service.dart';
import '../../../core/config/app_config.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/crypto/master_key.dart';
import '../../../core/notifications/system_notifier.dart';
import '../../../core/platform/minimal_background_mode.dart';
import '../../../core/preferences/preferences_provider.dart';
import '../../../core/realtime/peer_link.dart';
import '../../../core/platform/network_cost.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../../core/realtime/webrtc_connector.dart';
import '../../../core/session/session_store.dart';
import '../../../core/storage/blob_store.dart';
import '../../../core/storage/media_vault.dart';
import '../../auth/providers/auth_providers.dart';
import '../../calls/models/call.dart';
import '../../calls/providers/device_controls.dart';
import '../../calls/providers/media_settings_provider.dart';
import '../../cast/services/cast_service.dart';
import '../../groups/models/group_state.dart';
import '../../../core/background/background_connection.dart';
import '../../../core/storage/json_store.dart';
import '../../activities/services/activity_service.dart';
import '../../stories/services/story_service.dart';
import '../../calls/services/group_call_service.dart';
import '../../groups/widgets/group_member.dart';
import '../../calls/services/call_media.dart';
import '../../calls/services/call_service.dart';
import '../../calls/services/webrtc_call_media.dart';
import '../../calls/widgets/screen_source_picker.dart';
import '../../home/home_navigation.dart';
import '../../profile/profile.dart';
import '../../profile/profile_providers.dart';
import '../../saved_notes/notes_sync.dart';
import '../../saved_notes/saved_notes.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../models/contact.dart';
import '../models/contact_settings.dart';
import '../models/message_content.dart';
import '../models/presence.dart';
import '../../media/services/transfer_profile.dart';
import 'outgoing_media.dart';
import '../services/blob_exchange.dart';
import '../services/chat_history.dart';
import '../services/chat_service.dart';
import '../services/key_directory.dart';
import '../services/media_service.dart';
import '../services/sticker_library.dart';
import '../services/sticker_sync.dart';
import '../services/whatsapp_mirror.dart';
import '../../../core/realtime/network_watch.dart';
import '../services/folder_stickers.dart';
import '../services/message_alerts.dart';
import '../services/message_cipher.dart';
import '../services/peer_transport.dart';
import '../services/whatsapp_import_service.dart';
import '../../security/services/key_verification_service.dart';
import '../../security/services/double_ratchet_service.dart';
import '../../security/services/ratchet_store.dart';
import '../../servers/models/server.dart';
import '../../servers/services/chat_server_link.dart';
import '../../servers/services/server_node.dart';
import '../../servers/services/servers_api.dart';
import '../../servers/services/servers_hub.dart';
import '../../../core/storage/sealed_documents.dart';
import '../../settings/providers/appearance_provider.dart';
import '../../settings/services/theme_sync.dart';
import '../../calls/providers/soundboard_providers.dart';
import '../../calls/services/soundboard_service.dart';
import '../../calls/services/peer_volumes.dart';
import 'expression_providers.dart';
import 'friends_providers.dart';
import '../services/image_depth.dart';

class ChatState {
  const ChatState({
    this.conversations = const {},
    this.presence = const {},
    this.unread = const {},
    this.profiles = const {},
    this.pinned = const [],
    this.archived = const {},
    this.identityWarnings = const {},
    this.ownPresence = PresenceStatus.online,
    this.connected = false,
    this.nicknames = const {},
    this.mutes = const {},
    this.calls = const [],
    this.missedCalls = 0,
    this.groups = const {},
    this.leftGroups = const {},
    this.groupSince = const {},
    this.handles = const {},
    this.ephemeralTimers = const {},
  });

  final Map<String, List<ChatMessage>> conversations;
  final Map<String, PresenceStatus> presence;
  final Map<String, int> unread;
  final Map<String, Profile> profiles;
  final List<String> pinned;
  final Set<String> archived;
  final Set<String> identityWarnings;
  final PresenceStatus ownPresence;
  final bool connected;
  final Map<String, String> nicknames;
  final Map<String, Mute> mutes;
  final List<CallRecord> calls;
  final int missedCalls;
  final Map<String, GroupState> groups;
  final Set<String> leftGroups;
  final Map<String, int> groupSince;
  final Map<String, String> handles;
  final Map<String, int> ephemeralTimers;

  bool inGroup(String groupId) => groups.containsKey(groupId) && !leftGroups.contains(groupId) && groups[groupId]!.members.isNotEmpty;

  List<ChatMessage> messagesFor(String peerId) => conversations[peerId] ?? const [];

  PresenceStatus presenceOf(String userId) => presence[userId] ?? PresenceStatus.offline;

  Profile profileOf(String userId) => profiles[userId] ?? const Profile();

  int get totalUnread => unread.values.fold(0, (sum, count) => sum + count);

  ChatMessage? lastMessage(String peerId) {
    final messages = conversations[peerId];
    return messages == null || messages.isEmpty ? null : messages.last;
  }
}

class ChatController extends Notifier<ChatState> {
  ChatService? _service;
  RealtimeClient? _client;

  void _networkChanged() {
    _client?.networkChanged();
    _transport?.networkChanged();
  }

  String _userId = '';
  PresenceStatus _ownPresence = PresenceStatus.online;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  @override
  ChatState build() {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session));
    ref.onDispose(_teardown);
    if (session == null) {
      unawaited(ref.read(backgroundConnectionProvider).stop());
      return const ChatState();
    }
    _userId = session.userId;
    if (ref.read(appPreferencesProvider).backgroundConnection(_userId)) unawaited(ref.read(backgroundConnectionProvider).start());
    _ownPresence = PresenceStatus.fromWire(ref.read(appPreferencesProvider).presence(_userId));
    unawaited(_setup(session));
    ref.listen(ownProfileProvider, (previous, profile) {
      _shareProfile(profile, _friendIds());
      if (previous?.updatedAt != profile.updatedAt) _shareOwnProfile(profile);
    });
    return ChatState(ownPresence: _ownPresence);
  }

  Iterable<String> _friendIds() => {...ref.read(friendsProvider).accepted.map((friend) => friend.id), ...?_service?.groupMembers};

  void _shareProfile(Profile profile, Iterable<String> friendIds) {
    if (profile.updatedAt == 0) return;
    unawaited(_service?.shareProfile(profile, friendIds));
  }

  static const ownProfileFrame = 'own_profile';

  void _shareOwnProfile(Profile profile) {
    final session = ref.read(authControllerProvider).session;
    if (profile.updatedAt == 0 || session == null) return;
    unawaited(_service?.sendLive(session.userId, ownProfileFrame, {'profile': profile.toJson()}));
  }

  final _peerReady = StreamController<String>.broadcast();
  final _callServices = StreamController<CallService?>.broadcast();
  CallService? _calls;
  Timer? _janitor;

  CallService? get callService => _calls;
  Stream<CallService?> get callServices => _callServices.stream;
  final _storyServices = StreamController<StoryService?>.broadcast();
  StoryService? _stories;

  StoryService? get storyService => _stories;
  Stream<StoryService?> get storyServices => _storyServices.stream;
  final _groupCallServices = StreamController<GroupCallService?>.broadcast();
  GroupCallService? _groupCalls;

  GroupCallService? get groupCallService => _groupCalls;
  Stream<GroupCallService?> get groupCallServices => _groupCallServices.stream;
  final _activityServices = StreamController<ActivityService?>.broadcast();
  ActivityService? _activities;

  ActivityService? get activityService => _activities;
  Stream<ActivityService?> get activityServices => _activityServices.stream;
  final _serversHubs = StreamController<ServersHub?>.broadcast();
  ServersHub? _serversHub;
  StickerSync? _stickerSync;
  WhatsAppMirror? _mirror;
  StreamSubscription<void>? _network;
  ThemeSync? _themeSync;
  SoundboardService? _soundboard;

  ServersHub? get serversHub => _serversHub;
  Stream<ServersHub?> get serversHubs => _serversHubs.stream;
  final _messageSound = MessageSound();
  AppLifecycleListener? _lifecycle;
  PeerTransport? _transport;

  List<LinkReport> connectionReport() => _transport?.diagnostics() ?? const [];

  void measureDelays() => _transport?.measureDelays();

  bool get relayConnected => _transport?.relayConnected ?? false;
  BlobExchange? _exchange;
  MediaService? _mediaService;
  Future<IceConfig?>? _ice;
  DateTime _iceFetchedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Stream<String> get peerReady => _peerReady.stream;

  static const _iceLifetime = Duration(minutes: 30);

  Future<IceConfig> _iceConfig(ApiClient api, String userId) async {
    if (_ice == null || DateTime.now().difference(_iceFetchedAt) >= _iceLifetime) {
      _iceFetchedAt = DateTime.now();
      _ice = _fetchIce(api);
    }
    final pending = _ice!;
    final servers = await pending;
    if (servers == null && identical(pending, _ice)) _ice = null;
    return servers ?? const IceConfig();
  }

  Future<IceConfig?> _fetchIce(ApiClient api) async {
    try {
      return IceConfig.fromJson(await api.getJson('/api/auth/turn-credentials'));
    } on ApiException {
      return null;
    }
  }

  Future<void> _setup(Session session) async {
    final store = ref.read(sessionStoreProvider);
    final api = ref.read(apiClientProvider);
    final preferences = ref.read(appPreferencesProvider);
    final identity = await store.identityFor(session);
    final client = RealtimeClient(
      uri: appConfig.webSocketUri,
      token: () => api.token ?? session.token,
      deviceId: identity.deviceId,
      presence: _ownPresence.wire,
    );
    final keys = KeyDirectory(api, ownerId: session.userId);
    KeyVerificationService.pins = SharedPrefsPinStore(session.userId);
    final cipher = MessageCipher(
      userId: session.userId,
      identity: identity,
      ratchet: DoubleRatchetService(
        storage: StoredRatchetSessions(ref.read(ratchetStoreProvider)(session.userId, identity.deviceId)),
        myDeviceId: identity.deviceId,
        myIdentity: identity.encryptionPair,
      ),
    );
    final media = ref.read(mediaServiceProvider);
    _mediaService = media;
    final transport = PeerTransport(
      userId: session.userId,
      relay: client,
      keys: keys,
      cipher: cipher,
      connector: ref.read(peerConnectorProvider),
      ice: () => _iceConfig(api, session.userId),
      refreshRelay: client.refresh,
    );
    _network = networkChanges().listen((_) => _networkChanged());
    final exchange = BlobExchange(transport, ref.read(mediaVaultProvider));
    media.transferLevel = TransferLevel.fromString(ref.read(appPreferencesProvider).mediaTransferLevel(_userId));
    media.attach(exchange);
    if (PhoneGallery.available) media.onArrived = (attachment) => unawaited(_addToGallery(attachment));
    final service = ChatService(
      userId: session.userId,
      transport: transport,
      keys: keys,
      cipher: cipher,
      history: EncryptedChatHistory(session.userId),
      onAttachmentReleased: media.release,
      backlog: transport.bufferedAmount,
      linkOpen: transport.canDeliver,
      wake: transport.wake,
    )..readReceipts = preferences.readReceipts(session.userId);
    final volumes = PeerVolumes(
      saved: preferences.peerVolumes(session.userId),
      save: (encoded) => unawaited(preferences.setPeerVolumes(session.userId, encoded)),
    );
    final calls = CallService(
      volumes: volumes,
      userId: session.userId,
      transport: transport,
      keys: keys,
      cipher: cipher,
      media: ref.read(callMediaProvider),
      ice: () => _iceConfig(api, session.userId),
      openDevices: transport.openDevices,
      silenced: (peerId) => service.muteOf(peerId)?.calls ?? false,
      onRecord: service.recordCall,
      busy: () => (_groupCalls?.call?.joined ?? false) || (_serversHub?.voice.active ?? false),
      audioDefaults: () => ref.read(audioPreferenceProvider),
    );
    final groupCalls = GroupCallService(
      volumes: volumes,
      userId: session.userId,
      transport: transport,
      keys: keys,
      cipher: cipher,
      media: ref.read(callMediaProvider),
      ice: () => _iceConfig(api, session.userId),
      openDevices: transport.openDevices,
      members: (groupId) => GroupState.isGroupId(groupId) ? service.recipientsOf(groupId) : const [],
      busy: () => calls.call != null || (_serversHub?.voice.active ?? false),
      silenced: (groupId) => service.muteOf(groupId)?.calls ?? false,
      onRecord: service.recordCall,
      audioDefaults: () => ref.read(audioPreferenceProvider),
    );
    service.onGroupMembers = (members) => unawaited(_allowContacts(api, members));
    final stories = StoryService(
      userId: session.userId,
      chat: service,
      store: EncryptedJsonStore('stories', session.userId),
      isFriend: (id) => ref.read(friendsProvider).accepted.any((friend) => friend.id == id),
      friends: () => ref.read(friendsProvider).accepted.map((friend) => friend.id),
      onRelease: (attachment) async {
        if (service.references(attachment.blobId) || await media.isPermanent(attachment)) return;
        await media.release(attachment);
      },
      onReceived: (story) {
        if (story.attachment case final attachment? when attachment.size <= 8 << 20) {
          unawaited(_prefetchStory(media, attachment, story.author));
        }
      },
    );
    _transport = transport;
    _exchange = exchange;
    _janitor?.cancel();
    _janitor = Timer(const Duration(seconds: 30), () {
      unawaited(cleanStorage());
      _janitor = Timer.periodic(const Duration(hours: 6), (_) => unawaited(cleanStorage()));
    });
    _calls = calls;
    if (!_callServices.isClosed) _callServices.add(calls);
    _groupCalls = groupCalls;
    if (!_groupCallServices.isClosed) _groupCallServices.add(groupCalls);
    _subscriptions
      ..add(transport.peerReady.listen(_peerReady.add))
      ..add(service.incoming.listen((event) => _alert(event.$1, event.$2)))
      ..add(
        ref.read(notifierProvider).taps.listen((key) {
          if (key != MessageAlerts.sharedKey) ref.read(chatNavigationProvider.notifier).open(key);
        }),
      )
      ..add(
        ref
            .read(notifierProvider)
            .actions
            .listen(
              (action) => unawaited(
                MessageAlerts.handle(
                  action,
                  notifier: ref.read(notifierProvider),
                  reply: (peerId, text) async => service.send(peerId, text),
                  markRead: service.markRead,
                  open: ref.read(chatNavigationProvider.notifier).open,
                ),
              ),
            ),
      );
    _lifecycle = AppLifecycleListener(
      onStateChange: (lifecycle) {
        _updateForeground();
        if (lifecycle == AppLifecycleState.resumed) {
          MinimalBackgroundMode.exit();
        }
        _applyIdle();
      },
    );
    MinimalBackgroundMode.registerOnClose(_handleMinimalBackgroundClose);
    DesktopWindow.visible.addListener(_updateForeground);
    DesktopWindow.focused.addListener(_updateForeground);
    _service = service;
    _updateForeground();
    _client = client;
    _subscriptions
      ..add(service.changes.listen((_) => _publish()))
      ..add(service.readElsewhere.listen((peerId) => unawaited(MessageAlerts.clear(ref.read(notifierProvider), peerId))))
      ..add(
        service.contactsOnline.listen((userId) {
          if (_friendIds().contains(userId)) _shareProfile(ref.read(ownProfileProvider), [userId]);
        }),
      )
      ..add(
        service.signals.listen((signal) {
          switch (signal) {
            case ChatSignal.friendsChanged:
              ref.read(friendsProvider.notifier).load();
            case ChatSignal.profileChanged:
              break;
          }
        }),
      )
      ..add(
        client.statusChanges.listen((status) {
          if (status == RealtimeStatus.connected) _shareProfile(ref.read(ownProfileProvider), _friendIds());
          if (status == RealtimeStatus.unauthorized || status == RealtimeStatus.revoked) {
            ref.read(authControllerProvider.notifier).logout();
          }
        }),
      );
    await service.start();
    unawaited(ref.read(outgoingMediaProvider.notifier).resume(session.userId, EncryptedJsonStore('outgoing', session.userId)));
    await stories.start();
    _stories = stories;
    if (!_storyServices.isClosed) _storyServices.add(stories);
    final activities = ActivityService(userId: session.userId, chat: service, store: EncryptedJsonStore('activities', session.userId));
    await activities.start();
    _activities = activities;
    if (!_activityServices.isClosed) _activityServices.add(activities);
    _subscriptions.add(transport.peerReady.listen((user) => unawaited(activities.peerReady(user))));
    final serversHub = ServersHub(
      userId: session.userId,
      publicKey: await MasterKey.fromBase64(session.masterPrivateKey).publicKey(),
      api: ServersApi(api),
      link: ChatServerLink(service, transport),
      documents: SealedDocuments(ref.read(blobStoreProvider), DocumentKeys(session.userId).load),
      signer: MasterKey.fromBase64(session.masterPrivateKey).sign,
      media: ref.read(callMediaProvider),
      ice: () => _iceConfig(api, session.userId),
      volumes: volumes,
      busy: () => calls.call != null || (groupCalls.call?.joined ?? false),
      onSound: (sound) {
        if (ref.read(appPreferencesProvider).messageSound(session.userId)) {
          unawaited(_messageSound.playAsset(sound));
        }
      },
      defaultTextChannel: tx(en: 'general', pt: 'geral', es: 'general'),
      defaultVoiceChannel: tx(en: 'Lounge', pt: 'Sala', es: 'Sala'),
    );
    serversHub.voice.audioDefaults = () => ref.read(audioPreferenceProvider);
    for (final type in [...ServerFrames.all, ServersHub.syncFrame]) {
      service.handle(type, (sender, body, {required copy}) async {
        if (!copy) await serversHub.onFrame(sender, type, body);
      });
    }
    _subscriptions.add(transport.peerReady.listen(serversHub.peerReady));
    final stickers = ref.read(stickerLibraryProvider);
    if (stickers != null) {
      final stickerSync = StickerSync(
        userId: session.userId,
        library: stickers,
        send: (type, body) => service.sendLive(session.userId, type, body),
        fetch: (attachment) => media.download(attachment, holders: [session.userId]),
      );
      for (final type in StickerSync.frames) {
        service.handle(type, (sender, body, {required copy}) async {
          if (!copy) await stickerSync.onFrame(sender, type, body);
        });
      }
      _subscriptions.add(transport.peerReady.listen(stickerSync.peerReady));
      _stickerSync = stickerSync;
    }
    final mirror = ref.read(whatsAppMirrorProvider);
    if (mirror != null) {
      final folders = ref.read(folderStickersProvider);
      mirror.attach(
        send: (type, body) => service.sendLive(session.userId, type, body),
        store: (bytes) => media.upload(WhatsAppMirror.rawFile(bytes) ?? (throw const StickerFailure('ERR_STICKER_NOT_IMAGE'))),
        list: () async {
          final folder = await folders.folder();
          return folder == null ? const <FolderSticker>[] : folders.list(folder);
        },
        read: folders.read,
      );
      for (final type in WhatsAppMirror.frames) {
        service.handle(type, (sender, body, {required copy}) async {
          if (!copy) await mirror.onFrame(sender, type, body);
        });
      }
      _subscriptions.add(transport.peerReady.listen(mirror.peerReady));
      _mirror = mirror;
      unawaited(Future<void>.delayed(const Duration(seconds: 20), () => _mirror?.refresh()));
    }
    final themeSync = ThemeSync(
      userId: session.userId,
      notifier: ref.read(appearanceProvider.notifier),
      send: (type, body) => service.sendLive(session.userId, type, body),
      photos: ThemePhotos.device(),
    );
    for (final type in ThemeSync.frames) {
      service.handle(type, (sender, body, {required copy}) async {
        if (!copy) await themeSync.onFrame(sender, type, body);
      });
    }
    _subscriptions.add(transport.peerReady.listen(themeSync.peerReady));
    _themeSync = themeSync;
    final soundboard = SoundboardService(
      userId: session.userId,
      transport: transport,
      keys: keys,
      cipher: cipher,
      peers: () {
        final call = calls.call;
        if (call != null && call.phase == CallPhase.active && call.peerDevice.isNotEmpty) return [(call.peerId, call.peerDevice)];
        final group = groupCalls.call;
        if (group != null && group.joined) return [for (final participant in group.participants.values) (participant.userId, participant.deviceId)];
        final voice = _serversHub?.voice.session;
        if (voice != null) {
          return [
            for (final key in voice.connected)
              if (key.split('|') case [final user, final device]) (user, device),
          ];
        }
        return const [];
      },
      onPlay: (bytes, name, from) {
        final deafened = (calls.call?.deafened ?? false) || (groupCalls.call?.deafened ?? false) || (_serversHub?.voice.session?.deafened ?? false);
        if (!deafened) unawaited(ref.read(soundboardPlayerProvider).play(bytes, ref.read(soundboardVolumeProvider)));
      },
    );
    _soundboard = soundboard;
    ref.read(soundboardServiceProvider.notifier).set(soundboard);
    final notes = ref.read(savedNotesProvider.notifier);
    final noteStore = notes.store;
    if (noteStore != null) {
      final notesSync = NotesSync(userId: session.userId, store: noteStore, send: (type, body) => service.sendLive(session.userId, type, body));
      for (final type in NotesSync.frames) {
        service.handle(type, (sender, body, {required copy}) async {
          if (!copy) await notesSync.onFrame(sender, type, body);
        });
      }
      _subscriptions.add(transport.peerReady.listen(notesSync.peerReady));
      notes.sync = notesSync;
    }
    service.handle(ownProfileFrame, (sender, body, {required copy}) async {
      final profile = Profile.fromJson(body['profile']);
      if (!copy && sender == session.userId && profile != null) await ref.read(ownProfileProvider.notifier).merge(profile);
    });
    _subscriptions.add(
      transport.peerReady.listen((user) {
        if (user == session.userId) _shareOwnProfile(ref.read(ownProfileProvider));
      }),
    );
    _subscriptions.add(
      serversHub.incomingPosts.listen((event) {
        final (node, post) = event;
        _notifyServerMention(session.userId, serversHub, node, post);
      }),
    );
    activities.externalMember = serversHub.activityMember;
    _serversHub = serversHub;
    if (!_serversHubs.isClosed) _serversHubs.add(serversHub);
    unawaited(serversHub.start());
    _applyIdle();
    final members = service.groupMembers;
    if (members.isNotEmpty) unawaited(_allowContacts(api, members));
    if (ref.read(friendsProvider).loading) await ref.read(friendsProvider.notifier).load();
    await client.connect();
  }

  void _publish() {
    final service = _service;
    if (service == null) return;
    state = ChatState(
      conversations: service.conversations,
      presence: service.presence,
      unread: service.unread,
      profiles: service.profiles,
      pinned: service.pinned,
      archived: service.archived,
      identityWarnings: service.identityWarnings,
      ownPresence: _ownPresence,
      connected: service.connected,
      nicknames: service.nicknames,
      mutes: service.mutes,
      calls: service.calls,
      missedCalls: service.missedCalls,
      groups: service.groups,
      leftGroups: {
        for (final id in service.groups.keys)
          if (!service.inGroup(id)) id,
      },
      groupSince: service.groupSince,
      handles: Map.unmodifiable(_handles),
      ephemeralTimers: service.ephemeralTimers,
    );
    DesktopWindow.setBadge(state.totalUnread);
  }

  Future<void> send(String peerId, String text, {Attachment? attachment, ReplyReference? replyTo, bool viewOnce = false}) async =>
      _service?.send(peerId, text, attachment: attachment, replyTo: replyTo, viewOnce: viewOnce);

  Future<void> markViewed(String peerId, String messageId) async => _service?.markViewed(peerId, messageId);

  Future<String?> sendContent(String peerId, MessageContent content, {ReplyReference? replyTo}) async =>
      _service?.send(peerId, '', content: content, replyTo: replyTo);

  Future<void> updateLocation(String peerId, String messageId, {double? latitude, double? longitude, double? accuracy, bool end = false}) async =>
      _service?.updateLocation(peerId, messageId, latitude: latitude, longitude: longitude, accuracy: accuracy, end: end);

  Future<void> vote(String peerId, String messageId, List<int> choices) async => _service?.vote(peerId, messageId, choices);

  Future<void> forward(Iterable<ChatMessage> messages, Iterable<String> peerIds) async {
    for (final peerId in peerIds) {
      for (final message in messages) {
        if (message.deleted) continue;
        await _service?.send(peerId, message.text, attachment: message.attachment, content: message.content, forwarded: true);
      }
    }
  }

  Future<void> react(String peerId, String messageId, String emoji) async => _service?.react(peerId, messageId, emoji);

  Future<void> edit(String peerId, String messageId, String text) async => _service?.edit(peerId, messageId, text);

  Future<void> deleteForEveryone(String peerId, String messageId) async => _service?.deleteForEveryone(peerId, messageId);

  void setNickname(String userId, String nickname) => _service?.setNickname(userId, nickname);

  void markCallsSeen() => _service?.markCallsSeen();

  static const recentSendGrace = Duration(days: 7);

  Future<void> _allowContacts(ApiClient api, Set<String> members) async {
    final ids = members.toList();
    for (var start = 0; start < ids.length; start += 256) {
      try {
        await api.post('/api/social/contacts/allowed', body: {'user_ids': ids.skip(start).take(256).toList()});
      } on ApiException {
        return;
      }
    }
    _service?.reachAll(members);
    await _loadHandles(api, members);
  }

  final Map<String, String> _handles = {};

  Future<void> _loadHandles(ApiClient api, Set<String> members) async {
    final friends = {for (final friend in ref.read(friendsProvider).accepted) friend.id};
    var changed = false;
    for (final id in members) {
      if (friends.contains(id) || _handles.containsKey(id) || id.isEmpty || id.length > 64 || id.contains('/')) continue;
      try {
        final user = await api.get('/api/social/users/${Uri.encodeComponent(id)}');
        final handle = user is Map ? user['handle'] : null;
        if (handle is String && handle.isNotEmpty && handle.length <= 64) {
          _handles[id] = handle;
          changed = true;
        }
      } on ApiException {
        continue;
      }
    }
    if (changed && _service != null) _publish();
  }

  Future<GroupState?> createGroup(String name, Iterable<String> members, {String photo = ''}) async => _service?.createGroup(name, members, photo: photo);

  Future<GroupState?> updateGroup(String groupId, GroupState Function(GroupState current) change, {Iterable<String> notify = const []}) async =>
      _service?.updateGroup(groupId, change, notify: notify);

  Future<bool> leaveGroup(String groupId, {String? heir}) async => await _service?.leaveGroup(groupId, heir: heir) ?? false;

  Future<int> cleanStorage() async {
    final service = _service;
    if (service == null) return 0;
    final preferences = ref.read(appPreferencesProvider);
    final media = ref.read(mediaServiceProvider);
    _mediaService = media;
    final vault = media.vault;
    final now = DateTime.now();
    final notes = await ref.read(savedNotesProvider.notifier).referencedBlobs();
    if (notes == null) return 0;
    await _serversHub?.ready;
    final permanent = await vault.permanentIds();
    final stickers = {for (final sticker in await ref.read(stickerLibraryProvider)?.load() ?? const <SavedSticker>[]) sticker.id, ...?await _mirror?.blobIds()};
    final before = (await vault.usage()).stored;
    final messageDays = preferences.messageMaxAgeDays(_userId);
    if (messageDays > 0) service.pruneMessages(now.subtract(Duration(days: messageDays)), keep: permanent);
    final referenced = {
      ...notes,
      ...?_stories?.protectedBlobs,
      ...?_serversHub?.blobIds,
      for (final messages in service.conversations.values)
        for (final message in messages)
          if (message.attachment != null) message.attachment!.blobId,
    };
    for (final id in await vault.ids(olderThan: const Duration(minutes: 10))) {
      if (!referenced.contains(id) && !stickers.contains(id) && !permanent.contains(id)) await vault.delete(id);
    }
    final limit = preferences.mediaLimitMb(_userId);
    final mediaDays = preferences.mediaMaxAgeDays(_userId);
    if (limit > 0 || mediaDays > 0) {
      await vault.enforce(
        maxBytes: limit << 20,
        maxAge: mediaDays > 0 ? Duration(days: mediaDays) : null,
        keep: {
          ...notes,
          ...stickers,
          ...service.protectedBlobs(now.subtract(recentSendGrace)),
          ...?_stories?.protectedBlobs,
          ...?_serversHub?.ownBlobsSince(now.subtract(recentSendGrace)),
        },
      );
    }
    await vault.flush();
    media.clearMemory();
    final freed = before - (await vault.usage()).stored;
    return freed > 0 ? freed : 0;
  }

  void deleteCall(int index) => _service?.deleteCall(index);

  void clearCalls() => _service?.clearCalls();

  (int, int, int) restore(Map<String, List<ChatMessage>> conversations, Map<String, String> nicknames) =>
      _service?.restore(conversations, nicknames) ?? (0, 0, 0);

  int importWhatsApp(String peerId, WhatsAppChat chat) => _service?.importWhatsApp(peerId, chat) ?? 0;

  void mute(String userId, {required bool messages, required bool calls, Duration? duration}) =>
      _service?.mute(userId, messages: messages, calls: calls, duration: duration);

  void unmute(String userId) => _service?.unmute(userId);

  void setEphemeralTimer(String peerId, int? durationSeconds) => _service?.setEphemeralTimer(peerId, durationSeconds);

  bool references(String blobId) => _service?.references(blobId) ?? false;

  Future<void> sendSticker(String peerId, {String? builtin, Attachment? attachment, ReplyReference? replyTo}) async {
    if ((builtin == null) == (attachment == null)) return;
    await _service?.send(
      peerId,
      '',
      attachment: attachment,
      content: StickerContent(builtin: builtin),
      replyTo: replyTo,
    );
  }

  Future<void> sendGif(String peerId, Uint8List bytes, String title, {ReplyReference? replyTo}) async {
    final prepared = await PreparedFile.prepare(bytes, 'gif.gif', asImage: true);
    if (prepared.mime != 'image/gif') throw const MediaException('ERR_MEDIA_TAMPERED');
    final attachment = await ref.read(mediaServiceProvider).upload(prepared);
    await _service?.send(
      peerId,
      '',
      attachment: attachment,
      content: GifContent(title: title),
      replyTo: replyTo,
    );
  }

  Future<void> sendFile(String peerId, PreparedFile file, {String caption = '', ReplyReference? replyTo, bool viewOnce = false}) async {
    final attachment = await ref.read(mediaServiceProvider).upload(file, allowStreaming: !viewOnce);
    final sent = await _service?.send(peerId, caption, attachment: attachment, replyTo: replyTo, viewOnce: viewOnce);
    if (sent == null) throw const MediaException('ERR_SEND_FAILED');
  }

  Future<void> retry(String peerId, String messageId) async => _service?.retry(peerId, messageId);

  Future<void> trustIdentity(String peerId) async => _service?.trustIdentity(peerId);

  Future<String?> sealRequestNote(String targetId, String note) async => _service?.sealRequestNote(targetId, note);

  Future<String?> openRequestNote(String senderId, String sealed) async => _service?.openRequestNote(senderId, sealed);

  void closeConversation(String peerId) => _service?.closeConversation(peerId);

  void openConversation(String? peerId) {
    _service?.openConversation(peerId);
    if (peerId != null) unawaited(MessageAlerts.clear(ref.read(notifierProvider), peerId));
  }

  String? get activeConversation => _service?.activeConversation;

  static bool belongsInGallery(ChatMessage message, {required bool disappearing}) {
    final attachment = message.attachment;
    if (attachment == null || disappearing || message.deleted || message.viewOnce || message.content != null) return false;
    return (attachment.isImage || attachment.mime.startsWith('video/')) && PhoneGallery.accepts(attachment.mime);
  }

  bool galleryAllowed(String peerId) => ref.read(appPreferencesProvider).saveToGallery(_userId) && (_service?.ephemeralTimers[peerId] ?? 0) == 0;

  Future<void> _addToGallery(Attachment attachment) async {
    final found = _service?.holding(attachment.blobId);
    if (found == null || !galleryAllowed(found.$1) || !belongsInGallery(found.$2, disappearing: false)) return;
    final path = await temporaryPath('gallery-${attachment.blobId}');
    try {
      if (!await ref.read(mediaVaultProvider).assembleToFile(attachment.blobId, path)) return;
      final at = found.$2.date;
      await const PhoneGallery().save(path, name: PhoneGallery.nameFor(attachment.blobId, attachment.mime, at), mime: attachment.mime, at: at);
    } on Exception {
      return;
    } finally {
      await deleteTemporary(path);
    }
  }

  void _alert(String peerId, ChatMessage message) {
    final service = _service;
    if (service == null) return;
    final preferences = ref.read(appPreferencesProvider);
    final media = ref.read(mediaServiceProvider);
    media.setAutoDownloadPolicy(
      mode: preferences.autoDownloadMode(_userId),
      categories: preferences.autoDownloadCategories(_userId),
      limitMb: preferences.autoDownloadLimitMb(_userId),
      onMobileData: preferences.autoDownloadOnMobileData(_userId),
    );
    final attachment = message.attachment;
    if (attachment != null) {
      unawaited(media.autoDownload(attachment, holders: [peerId]));
    }
    final settings = AlertSettings(
      notifications: preferences.notifications(_userId),
      sound: preferences.messageSound(_userId),
      quietWhenBusy: preferences.quietWhenBusy(_userId),
      detail: preferences.notificationDetail(_userId),
      calm: AccessibilityService().prefs.silenceInterface,
      presence: _ownPresence,
    );
    final decision = MessageAlerts.decide(settings, mute: service.muteOf(peerId), viewing: service.foreground && service.activeConversation == peerId);
    final soundHere = decision.sound && (service.foreground || MessageAlerts.soundInApp);
    if (soundHere) unawaited(_messageSound.play());
    if (!decision.notify) return;
    final group = service.groups[peerId];
    final sender = group == null
        ? ref.read(contactProvider(peerId))?.name ?? tx(en: 'Unknown', pt: 'Desconhecido', es: 'Desconocido')
        : ref.read(groupMemberProvider(message.senderId)).name;
    final text = MessageAlerts.text(settings.detail, peerId: peerId, sender: sender, message: message, group: group?.name);
    unawaited(
      ref
          .read(notifierProvider)
          .show(text.key, title: text.title, body: text.body, sound: decision.sound && !soundHere, actions: MessageAlerts.actionsFor(text.key)),
    );
  }

  void _notifyServerMention(String userId, ServersHub hub, ServerNode node, ServerPost post) {
    if (post.author == userId) return;
    final text = post.text.trim();
    if (text.isEmpty) return;
    final preferences = ref.read(appPreferencesProvider);
    if (!preferences.notifications(userId)) return;
    if (preferences.serverMuted(userId, node.serverId)) return;
    if (preferences.channelMuted(userId, node.serverId, post.channel)) return;

    final myNick = node.myNickname;
    final mentionsEveryone = text.contains('@everyone') || text.contains('@here');
    final mentionsMe = mentionsEveryone || text.contains('@$userId') || (myNick.isNotEmpty && text.contains('@$myNick'));
    if (!mentionsMe) return;

    final server = hub.server(node.serverId);
    final channelName = node.state?.channel(post.channel)?.name ?? post.channel;
    final authorNick = node.nicknameOf(post.author);
    final authorName = authorNick.isNotEmpty ? authorNick : post.author.substring(0, post.author.length.clamp(0, 6));
    final title = '${server?.name ?? 'Server'} #$channelName';
    final body = '$authorName: $text';

    unawaited(
      ref.read(notifierProvider).show('srv:${node.serverId}:${post.channel}:${post.id}', title: title, body: body, sound: preferences.messageSound(userId)),
    );
  }

  bool setPinned(Iterable<String> peerIds, bool pinned) => _service?.setPinned(peerIds, pinned) ?? false;

  void setArchived(Iterable<String> peerIds, bool archived) => _service?.setArchived(peerIds, archived);

  void deleteConversations(Iterable<String> peerIds) => _service?.deleteConversations(peerIds);

  void deleteMessage(String peerId, String messageId) => _service?.deleteMessage(peerId, messageId);

  Future<void> setReadReceipts(bool value) async {
    _service?.readReceipts = value;
    await ref.read(appPreferencesProvider).setReadReceipts(_userId, value);
  }

  Future<void> setPresence(PresenceStatus status) async {
    _ownPresence = status;
    _service?.setPresence(status);
    if (_service == null) {
      state = ChatState(ownPresence: status);
    } else {
      _publish();
    }
    await ref.read(appPreferencesProvider).setPresence(_userId, status.wire);
  }

  Future<void> _handleMinimalBackgroundClose() async {
    final call = _calls?.call;
    if (call != null && !call.ringing) await _calls?.hangUp();
    final groupCall = _groupCalls?.call;
    if (groupCall != null && groupCall.joined) await _groupCalls?.leave();
    await _serversHub?.voice.leave();
    await CastService.stopAll();
    await _activities?.flush();
  }

  static const idleCheckEvery = Duration(minutes: 1);
  Timer? _idleCheck;

  bool get _onScreen {
    return WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  bool get _inCall => _calls?.call != null || (_groupCalls?.call?.joined ?? false) || (_serversHub?.voice.active ?? false);

  static bool get _alwaysOn =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS);

  void _applyIdle() {
    final idle = !_alwaysOn && !_onScreen && !_inCall;
    _service?.idle = idle;
    if (idle) {
      unawaited(_network?.cancel());
      _network = null;
    } else if (_transport != null) {
      _network ??= networkChanges().listen((_) => _networkChanged());
    }
    _client?.background = idle;
    _transport?.background = idle;
    _serversHub?.background = idle;
    if (_onScreen) {
      _idleCheck?.cancel();
      _idleCheck = null;
    } else {
      _idleCheck ??= Timer.periodic(idleCheckEvery, (_) => _applyIdle());
    }
  }

  Future<void> _prefetchStory(MediaService media, Attachment attachment, String author) async {
    if (await NetworkCost.metered()) return;
    await media.download(attachment, holders: [author]).then<void>((_) {}, onError: (Object _) {});
  }

  void _updateForeground() {
    final service = _service;
    if (service == null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    service.foreground = (lifecycle == null || lifecycle == AppLifecycleState.resumed) && DesktopWindow.visible.value && DesktopWindow.focused.value;
  }

  void _teardown() {
    DesktopWindow.visible.removeListener(_updateForeground);
    DesktopWindow.focused.removeListener(_updateForeground);
    DesktopWindow.setBadge(0);
    _idleCheck?.cancel();
    _idleCheck = null;
    MinimalBackgroundMode.unregisterOnClose(_handleMinimalBackgroundClose);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _lifecycle?.dispose();
    _lifecycle = null;
    _janitor?.cancel();
    _janitor = null;
    unawaited(_messageSound.dispose());
    _mediaService?.attach(null);
    _mediaService = null;
    final calls = _calls;
    _calls = null;
    if (!_callServices.isClosed) _callServices.add(null);
    unawaited(calls?.dispose());
    final groupCalls = _groupCalls;
    _groupCalls = null;
    if (!_groupCallServices.isClosed) _groupCallServices.add(null);
    unawaited(groupCalls?.dispose());
    final stories = _stories;
    _stories = null;
    if (!_storyServices.isClosed) _storyServices.add(null);
    unawaited(stories?.dispose());
    final activities = _activities;
    _activities = null;
    if (!_activityServices.isClosed) _activityServices.add(null);
    unawaited(_stickerSync?.dispose());
    _stickerSync = null;
    _mirror?.detach();
    _mirror = null;
    unawaited(_network?.cancel());
    _network = null;
    unawaited(_themeSync?.dispose());
    _themeSync = null;
    unawaited(_soundboard?.dispose());
    _soundboard = null;
    final serversHub = _serversHub;
    _serversHub = null;
    if (!_serversHubs.isClosed) _serversHubs.add(null);
    unawaited(serversHub?.dispose());
    unawaited(activities?.dispose());
    _exchange?.dispose();
    _service?.dispose();
    _transport?.dispose();
    _client?.dispose();
    _service = null;
    _transport = null;
    _exchange = null;
    _client = null;
  }
}

final chatControllerProvider = NotifierProvider<ChatController, ChatState>(ChatController.new);

final contactsProvider = Provider<List<Contact>>((ref) {
  final friends = ref.watch(friendsProvider.select((state) => state.accepted));
  return ref
      .watch(
        chatControllerProvider.select(
          (chat) => _Contacts([
            for (final friend in friends)
              Contact(
                friend: friend,
                profile: chat.profileOf(friend.id),
                presence: chat.presenceOf(friend.id),
                nickname: chat.nicknames[friend.id] ?? '',
                mute: chat.mutes[friend.id],
              ),
          ]),
        ),
      )
      .list;
});

class _Contacts {
  const _Contacts(this.list);

  final List<Contact> list;

  @override
  bool operator ==(Object other) => other is _Contacts && listEquals(other.list, list);

  @override
  int get hashCode => Object.hashAll(list);
}

final contactProvider = Provider.family<Contact?, String>((ref, id) => ref.watch(contactsProvider).where((contact) => contact.id == id).firstOrNull);

class DraftsController extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
    return const {};
  }

  void set(String peerId, String text) {
    final trimmed = text.trim();
    if ((state[peerId] ?? '') == text || (trimmed.isEmpty && !state.containsKey(peerId))) return;
    state = {...state}..removeWhere((key, _) => key == peerId);
    if (trimmed.isNotEmpty) state = {...state, peerId: text};
  }
}

final draftsProvider = NotifierProvider<DraftsController, Map<String, String>>(DraftsController.new);

final requestNoteProvider = FutureProvider.family<String?, (String, String)>((ref, key) async {
  ref.watch(chatControllerProvider.select((chat) => chat.connected));
  return ref.read(chatControllerProvider.notifier).openRequestNote(key.$1, key.$2);
});

final peerConnectorProvider = Provider<PeerConnector>((ref) => const WebRtcConnector());

final blobStoreProvider = Provider<BlobStore>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  return userId == null ? MemoryBlobStore() : openBlobStore(userId);
});

final mediaVaultProvider = Provider<MediaVault>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  final store = ref.watch(blobStoreProvider);
  if (userId == null) return MediaVault(store, () async => SecretKey(List.filled(32, 0)));
  final keys = VaultKeys(userId);
  return MediaVault(store, keys.load);
});

final permanentMediaProvider = FutureProvider<Set<String>>((ref) => ref.watch(mediaVaultProvider).permanentIds());

final mediaServiceProvider = Provider<MediaService>((ref) => MediaService(ref.watch(mediaVaultProvider), legacy: ref.watch(blobStoreProvider)));

class BlobRequest {
  const BlobRequest(this.attachment, this.holders);

  final Attachment attachment;
  final List<String> holders;

  @override
  bool operator ==(Object other) => other is BlobRequest && other.attachment == attachment && other.holders.join('|') == holders.join('|');

  @override
  int get hashCode => Object.hash(attachment, holders.join('|'));
}

final localAttachmentProvider = FutureProvider.autoDispose.family<Uint8List?, Attachment>((ref, attachment) async {
  final bytes = await ref.watch(mediaServiceProvider).local(attachment);
  return bytes == null || !attachment.isImage ? bytes : ImageDepth.forDisplay(bytes);
});

final attachmentBytesProvider = FutureProvider.autoDispose.family<Uint8List, BlobRequest>((ref, request) async {
  var failed = false;
  final subscription = ref.read(chatControllerProvider.notifier).peerReady.listen((userId) {
    if (failed && request.holders.contains(userId)) ref.invalidateSelf();
  });
  ref.onDispose(subscription.cancel);
  try {
    final bytes = await ref.watch(mediaServiceProvider).download(request.attachment, holders: request.holders);
    return request.attachment.isImage ? await ImageDepth.forDisplay(bytes) : bytes;
  } on Object {
    failed = true;
    rethrow;
  }
});

final notifierProvider = Provider<AlertNotifier>((ref) => SystemNotifier());

final ratchetStoreProvider = Provider<JsonStore Function(String userId, String deviceId)>(
  (ref) =>
      (userId, deviceId) => EncryptedJsonStore('ratchet.$deviceId', userId),
);

final callMediaProvider = Provider<CallMedia>(
  (ref) => WebRtcCallMedia(
    settings: () => ref.read(mediaSettingsProvider),
    chooseScreen: (sources, offerAudio) async {
      final context = appNavigatorKey.currentContext;
      return context == null ? null : pickScreenSource(context, sources, offerAudio: offerAudio);
    },
  ),
);

class MessageSound {
  final Set<AudioPlayer> _players = {};
  final Map<String, DateTime> _lastStart = {};

  static const burst = Duration(milliseconds: 400);
  static const _longest = Duration(seconds: 15);

  Future<void> play() => playAsset(MessageAlerts.soundInApp ? 'sounds/new_message_wake.mp3' : 'sounds/new_message.mp3');

  Future<void> playAsset(String assetPath, {double volume = 0.6}) async {
    final now = DateTime.now();
    final last = _lastStart[assetPath];
    if (last != null && now.difference(last) < burst) return;
    _lastStart[assetPath] = now;
    final player = AudioPlayer();
    _players.add(player);
    var released = false;
    Future<void> release() async {
      if (released) return;
      released = true;
      _players.remove(player);
      try {
        await player.dispose();
      } on Object {
        return;
      }
    }

    player.onPlayerComplete.first.then((_) => release(), onError: (Object _) => release()).ignore();
    Timer(_longest, () => unawaited(release()));
    try {
      await player.setReleaseMode(ReleaseMode.release);
      await player.play(AssetSource(assetPath), volume: volume);
    } on Object {
      await release();
    }
  }

  Future<void> dispose() async {
    final players = [..._players];
    _players.clear();
    for (final player in players) {
      try {
        await player.dispose();
      } on Object {
        continue;
      }
    }
  }
}

final backgroundConnectionProvider = Provider<BackgroundConnection>((ref) => const BackgroundConnection());
