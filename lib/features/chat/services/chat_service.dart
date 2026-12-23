import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/crypto/identity.dart';
import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../profile/profile.dart';
import '../models/attachment.dart';
import '../../calls/models/call.dart';
import '../../groups/models/group_state.dart';
import '../models/chat_message.dart';
import '../models/contact_settings.dart';
import '../models/message_content.dart';
import '../models/presence.dart';
import 'chat_history.dart';
import 'key_directory.dart';
import 'message_cipher.dart';
import 'whatsapp_import_service.dart';
import '../../../core/time/network_clock.dart';

enum ChatSignal { friendsChanged, profileChanged }

typedef ExtensionHandler = Future<void> Function(String senderId, Map<String, dynamic> body, {required bool copy});

class ChatService {
  ChatService({
    required this.userId,
    required this._transport,
    required this._keys,
    required this._cipher,
    required this._history,
    this.onAttachmentReleased,
    this.backlog,
    this.linkOpen,
    this.wake,
    Duration retryEvery = const Duration(seconds: 20),
  }) {
    _subscriptions.add(_transport.events.listen(_onEvent));
    _subscriptions.add(
      _transport.statusChanges.listen((status) {
        if (status == RealtimeStatus.connected) {
          _transport.send('sync_presence');
          _transport.reach(userId);
          unawaited(_flushOutbox());
        }
        _emit();
      }),
    );
    _sweepTimer = Timer.periodic(const Duration(seconds: 30), (_) => _sweepEphemeral());
    _retryTimer = Timer.periodic(retryEvery, (_) => unawaited(_retryWaiting()));
  }

  static const maxPinned = 3;
  static const ratchetResetType = 'ratchet_reset';
  static const ratchetResetInterval = Duration(seconds: 30);
  static const ratchetResetMaxAge = Duration(minutes: 5);
  final _ratchetResets = <String, DateTime>{};

  final String userId;
  final RealtimeTransport _transport;
  final KeyDirectory _keys;
  final MessageCipher _cipher;
  final ChatHistory _history;
  final Future<void> Function(Attachment attachment)? onAttachmentReleased;
  final int Function(String userId, String deviceId)? backlog;
  final bool Function(String userId, String deviceId)? linkOpen;
  final void Function(String userId, String deviceId, String type, {bool retry})? wake;
  final Map<String, Map<String, List<String>>> _syncIds = {};
  final Map<String, Future<void>> _syncQueue = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, List<ChatMessage>> _conversations = {};
  final Map<String, PresenceStatus> _presence = {};
  final Map<String, int> _unread = {};
  final Map<String, int> _hinted = {};
  final Map<String, Profile> _profiles = {};
  final List<String> _pinned = [];
  final Set<String> _archived = {};
  final Set<String> _identityWarnings = {};
  final Map<String, PendingOperation> _operations = {};
  final Map<String, Set<String>> _awaiting = {};
  final Map<String, Set<String>> _reached = {};
  final Map<String, String> _nicknames = {};
  final Map<String, int> _ephemeralTimers = {};
  final Map<String, Mute> _mutes = {};
  final List<CallRecord> _calls = [];
  final Map<String, GroupState> _groups = {};
  final Set<String> _leftGroups = {};
  final Map<String, int> _groupSince = {};
  void Function(Set<String> members)? onGroupMembers;
  final Map<String, ExtensionHandler> _extensions = {};
  DateTime Function() now = NetworkClock.now;
  final _changes = StreamController<void>.broadcast();
  final _signals = StreamController<ChatSignal>.broadcast();
  final _contactsOnline = StreamController<String>.broadcast();
  final _readElsewhere = StreamController<String>.broadcast();
  Timer? _persist;
  Timer? _sweepTimer;
  Timer? _retryTimer;
  Future<void>? _flushing;
  bool _flushAgain = false;
  bool _disposed = false;
  String? _activeConversation;
  bool _foreground = true;
  bool idle = false;
  final _incoming = StreamController<(String, ChatMessage)>.broadcast();
  bool readReceipts = true;

  Stream<void> get changes => _changes.stream;
  Stream<ChatSignal> get signals => _signals.stream;
  Stream<String> get contactsOnline => _contactsOnline.stream;
  Stream<String> get readElsewhere => _readElsewhere.stream;
  Stream<(String, ChatMessage)> get incoming => _incoming.stream;
  bool get connected => _transport.isConnected;
  Map<String, List<ChatMessage>> get conversations => {for (final entry in _conversations.entries) entry.key: _published(entry.key, entry.value)};
  final Map<String, List<ChatMessage>> _lastPublished = {};

  List<ChatMessage> _published(String peerId, List<ChatMessage> messages) {
    final last = _lastPublished[peerId];
    if (last != null && _sameMessages(last, messages)) return last;
    return _lastPublished[peerId] = List.unmodifiable(messages);
  }

  static bool _sameMessages(List<ChatMessage> a, List<ChatMessage> b) {
    if (a.length != b.length) return false;
    for (var i = a.length - 1; i >= 0; i--) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  Map<String, PresenceStatus> get presence => Map.unmodifiable(_presence);
  Map<String, int> get unread => Map.unmodifiable(_unread);
  Map<String, Profile> get profiles => Map.unmodifiable(_profiles);
  Map<String, String> get nicknames => Map.unmodifiable(_nicknames);
  Map<String, int> get ephemeralTimers => Map.unmodifiable(_ephemeralTimers);
  List<CallRecord> get calls => List.unmodifiable(_calls);
  Map<String, GroupState> get groups => Map.unmodifiable(_groups);
  Map<String, int> get groupSince => Map.unmodifiable(_groupSince);
  bool inGroup(String groupId) => (_groups[groupId]?.isMember(userId) ?? false) && !_leftGroups.contains(groupId);
  Set<String> get groupMembers => {
    for (final group in _groups.values)
      if (inGroup(group.id))
        for (final member in group.members)
          if (member != userId) member,
  };
  int get missedCalls => _calls.takeWhile((call) => !call.seen).where((call) => call.missed).fold(0, (sum, call) => sum + call.count);
  Map<String, Mute> get mutes {
    final at = now();
    return {
      for (final entry in _mutes.entries)
        if (entry.value.activeAt(at)) entry.key: entry.value,
    };
  }

  List<String> get pinned => List.unmodifiable(_pinned);
  Set<String> get archived => Set.unmodifiable(_archived);
  Set<String> get identityWarnings => Set.unmodifiable(_identityWarnings);
  int get pendingOperations => _operations.length;

  Future<void> start() async {
    final snapshot = await _history.load();
    for (final entry in snapshot.conversations.entries) {
      _conversations.putIfAbsent(entry.key, () => []).addAll(entry.value);
    }
    _pinned.addAll(snapshot.pinned);
    _archived.addAll(snapshot.archived);
    _profiles.addAll(snapshot.profiles);
    _nicknames.addAll(snapshot.nicknames);
    _ephemeralTimers.addAll(snapshot.ephemeral);
    _mutes.addAll(snapshot.mutes);
    _calls.addAll(snapshot.calls);
    for (final group in snapshot.groups) {
      _groups[group.id] = group;
    }
    _leftGroups.addAll(snapshot.leftGroups);
    _groupSince.addAll(snapshot.groupSince);
    _unread.addAll(snapshot.unread);
    for (final operation in snapshot.operations) {
      _operations[operation.id] = operation;
    }
    for (final entry in snapshot.awaiting.entries) {
      _awaiting[entry.key] = {...entry.value};
    }
    _sweepEphemeral();
    _emit();
  }

  String? get activeConversation => _activeConversation;

  bool get foreground => _foreground;

  set foreground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    final peerId = _activeConversation;
    if (value && peerId != null) openConversation(peerId);
  }

  void openConversation(String? peerId) {
    _activeConversation = peerId;
    if (peerId == null || !_foreground) return;
    markRead(peerId);
  }

  void closeConversation(String peerId) {
    if (_activeConversation == peerId) _activeConversation = null;
  }

  bool _viewing(String peerId) => _foreground && _activeConversation == peerId;

  static const readSyncType = 'read_sync';

  void markRead(String peerId) {
    final unread = _unread.remove(peerId) != null;
    _hinted.remove(peerId);
    final ids = _markRead(peerId);
    if (unread || ids.isNotEmpty) unawaited(_shareRead(peerId, ids));
    _changed();
  }

  static const maxSharedReads = 64;

  final Map<String, Map<String, List<String>>> _readShares = {};

  Future<void> _shareRead(String peerId, List<String> ids) async {
    if (peerId == userId) return;
    final List<PublicDevice> devices;
    try {
      devices = (await _keys.keysFor(userId)).devices;
    } on Exception {
      return;
    }
    final latest = ids.length > maxOwedReads ? ids.sublist(ids.length - maxOwedReads) : ids;
    for (final device in devices) {
      if (device.deviceId == _cipher.identity.deviceId) continue;
      final pending = _readShares.putIfAbsent(device.deviceId, () => {});
      pending.remove(peerId);
      pending[peerId] = latest;
      while (pending.length > maxSharedReads) {
        pending.remove(pending.keys.first);
      }
      unawaited(_flushReadShares(device.deviceId));
    }
  }

  Future<void> _flushReadShares(String device) async {
    final pending = _readShares[device];
    if (pending == null) return;
    for (final MapEntry(key: peerId, value: ids) in [...pending.entries]) {
      if (!await _sendOwn(device, readSyncType, {'conversation': peerId, 'ids': ids})) return;
      if (identical(pending[peerId], ids)) pending.remove(peerId);
    }
    if (pending.isEmpty) _readShares.remove(device);
  }

  Future<void> _receiveReadSync(RealtimeEvent event) async {
    if (event.senderId != userId) return;
    final body = await _open(event);
    final peerId = body?['conversation'];
    final raw = body?['ids'];
    if (peerId is! String || raw is! List) return;
    final ids = raw.whereType<String>().toSet();
    final list = _conversations[peerId];
    var remaining = 0;
    if (list != null) {
      for (var index = 0; index < list.length; index++) {
        final message = list[index];
        if (message.senderId == userId || message.status == DeliveryStatus.read) continue;
        if (ids.contains(message.id)) {
          list[index] = message.withStatus(DeliveryStatus.read);
        } else {
          remaining++;
        }
      }
    }
    final count = _unread[peerId];
    if (remaining == 0) {
      _unread.remove(peerId);
      _hinted.remove(peerId);
    } else if (count != null && count > remaining) {
      _unread[peerId] = remaining;
    }
    _schedulePersist();
    _changed();
    if (remaining == 0 && !_readElsewhere.isClosed) _readElsewhere.add(peerId);
  }

  static String _newId() => Kdf.randomBytes(12).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static const maxTextLength = 8000;

  static const maxReactionLength = ChatMessage.maxReactionLength;

  Future<String?> send(
    String peerId,
    String text, {
    Attachment? attachment,
    ReplyReference? replyTo,
    bool forwarded = false,
    bool viewOnce = false,
    MessageContent? content,
  }) async {
    final trimmed = text.trim();
    if ((trimmed.isEmpty && attachment == null && content == null) || trimmed.length > maxTextLength) return null;
    if ((content?.needsImage ?? false) && !(attachment?.isImage ?? false)) return null;
    if (GroupState.isGroupId(peerId) && !(_groups[peerId]?.canSend(userId) ?? false)) return null;
    final message = ChatMessage(
      id: _newId(),
      text: trimmed,
      sentAt: now().millisecondsSinceEpoch,
      senderId: userId,
      status: DeliveryStatus.pending,
      attachment: attachment,
      replyTo: replyTo,
      forwarded: forwarded,
      viewOnce: viewOnce && !GroupState.isGroupId(peerId) && content == null && (attachment == null || !attachment.isFileKind),
      content: content is PollContent ? PollContent(question: content.question, options: content.options, multiple: content.multiple) : content,
    );
    _archived.remove(peerId);
    _store(peerId, message);
    await _deliver(peerId, message);
    return message.id;
  }

  Future<void> updateLocation(String peerId, String messageId, {double? latitude, double? longitude, double? accuracy, bool end = false}) async {
    final current = message(peerId, messageId);
    final location = current?.content;
    if (current == null || current.senderId != userId || current.deleted || location is! LocationContent) return;
    final at = now().millisecondsSinceEpoch;
    final next = location.updated(latitude: latitude, longitude: longitude, accuracy: accuracy, at: at, end: end);
    if (next == null) return;
    _replace(peerId, messageId, (message) => message.copyWith(content: next));
    _operations.removeWhere((_, operation) => operation.type == 'location_update' && operation.body['message_id'] == messageId);
    await _operate(peerId, 'location_update', {
      'message_id': messageId,
      'at': at,
      if (end) 'end': true else ...{'lat': next.latitude, 'lng': next.longitude, 'acc': next.accuracy},
    });
  }

  (String, ChatMessage)? holding(String blobId) {
    for (final MapEntry(key: peerId, value: messages) in _conversations.entries) {
      for (final message in messages.reversed) {
        if (message.attachment?.blobId == blobId) return (peerId, message);
      }
    }
    return null;
  }

  bool references(String blobId) => _conversations.values.any((messages) => messages.any((message) => message.attachment?.blobId == blobId));

  ChatMessage? message(String peerId, String messageId) => _conversations[peerId]?.where((message) => message.id == messageId).firstOrNull;

  void _replace(String peerId, String messageId, ChatMessage Function(ChatMessage message) update) {
    final list = _conversations[peerId];
    if (list == null) return;
    final index = list.indexWhere((message) => message.id == messageId);
    if (index < 0) return;
    list[index] = update(list[index]);
    _changed();
  }

  Future<void> react(String peerId, String messageId, String emoji) async {
    final current = message(peerId, messageId);
    if (current == null || current.deleted || emoji.isEmpty || emoji.length > maxReactionLength) return;
    final add = !(current.reactions[emoji]?.contains(userId) ?? false);
    _replace(peerId, messageId, (message) => message.toggleReaction(emoji, userId, add));
    await _operate(peerId, 'reaction', {'message_id': messageId, 'emoji': emoji, 'add': add});
  }

  Future<void> edit(String peerId, String messageId, String text) async {
    final trimmed = text.trim();
    final current = message(peerId, messageId);
    final editable = current != null && current.senderId == userId && !current.deleted;
    if (!editable || trimmed.isEmpty || trimmed.length > maxTextLength || trimmed == current.text) return;
    final editedAt = now().millisecondsSinceEpoch;
    _replace(peerId, messageId, (message) => message.copyWith(text: trimmed, editedAt: editedAt));
    await _operate(peerId, 'message_edit', {'message_id': messageId, 'text': trimmed, 'edited_at': editedAt});
  }

  Future<void> deleteForEveryone(String peerId, String messageId) async {
    final current = message(peerId, messageId);
    if (current == null || current.senderId != userId || current.deleted) return;
    _replace(peerId, messageId, (message) => message.copyWith(deleted: true));
    await _operate(peerId, 'message_delete', {'message_id': messageId});
  }

  Future<void> vote(String peerId, String messageId, List<int> choices) async {
    final current = message(peerId, messageId);
    final poll = current?.content;
    if (current == null || current.deleted || poll is! PollContent) return;
    final sanitized = poll.sanitize(choices);
    if (sanitized == null) return;
    _replace(peerId, messageId, (message) => message.copyWith(content: poll.withVote(userId, sanitized)));
    await _operate(peerId, 'poll_vote', {'message_id': messageId, 'choices': sanitized});
  }

  Future<void> markViewed(String peerId, String messageId) async {
    final current = message(peerId, messageId);
    if (current == null || !current.viewOnce || current.viewed || current.senderId == userId) return;
    _replace(peerId, messageId, (message) => message.copyWith(viewed: true));
    await _operate(peerId, 'once_viewed', {'message_id': messageId}, copyToOwnDevices: false);
  }

  void handle(String type, ExtensionHandler handler) => _extensions[type] = handler;

  void reachAll(Iterable<String> users) {
    for (final user in users) {
      if (user != userId) _transport.reach(user);
    }
  }

  Future<void> post(String peerId, String type, Map<String, dynamic> body, {bool copyToOwnDevices = false}) =>
      _operate(peerId, type, body, copyToOwnDevices: copyToOwnDevices);

  Future<void> _receiveExtension(RealtimeEvent event, ExtensionHandler handler, {required bool copy}) async {
    final body = await _open(event);
    if (body == null) return;
    await handler(event.senderId, body, copy: copy);
    final operationId = body['op'];
    if (operationId is String) _transport.send('op_ack', targetId: event.senderId, targetDeviceId: event.senderDeviceId, payload: {'op': operationId});
  }

  Future<bool> sendLive(String user, String type, Map<String, dynamic> body) async {
    var sent = false;
    try {
      for (final device in (await _keys.keysFor(user)).devices) {
        if (user == userId && device.deviceId == _cipher.identity.deviceId) continue;
        sent = _transport.send(type, targetId: user, targetDeviceId: device.deviceId, payload: await _cipher.encrypt(user, device, body)) || sent;
      }
    } on Exception {
      return false;
    }
    return sent;
  }

  List<String> recipientsOf(String conversation) => _recipients(conversation);

  Future<void> _operate(String peerId, String type, Map<String, dynamic> body, {bool copyToOwnDevices = true}) async {
    final id = _newId();
    final operation = PendingOperation(
      id: id,
      peerId: peerId,
      type: type,
      body: {...body, 'op': id, 'conversation': peerId, if (!copyToOwnDevices) 'private': true},
    );
    _operations[id] = operation;
    _schedulePersist();
    await _deliverOperation(operation);
  }

  Future<void> _deliverOperation(PendingOperation operation, {bool retry = false}) async {
    if (!_transport.isConnected) return;
    try {
      await _broadcast(
        operation.peerId,
        operation.type,
        operation.body,
        copyToOwnDevices: operation.body['private'] != true,
        trackingId: operation.id,
        retry: retry,
      );
    } on Exception {
      return;
    }
  }

  static String _deviceKey(String user, String device) => '$user|$device';

  List<String> _recipients(String conversation) {
    if (conversation == userId) return const [];
    if (!GroupState.isGroupId(conversation)) return [conversation];
    if (!inGroup(conversation)) return const [];
    return [
      for (final member in _groups[conversation]!.members)
        if (member != userId) member,
    ];
  }

  Future<bool> _broadcast(
    String conversation,
    String type,
    Map<String, dynamic> body, {
    bool copyToOwnDevices = true,
    String? trackingId,
    bool retry = false,
  }) async {
    final group = GroupState.isGroupId(conversation);
    final payload = group ? {...body, 'group': conversation} : body;
    final targets = <(String, PublicDevice, String)>[];
    Object? failure;
    for (final user in _recipients(conversation)) {
      try {
        for (final device in (await _keys.keysFor(user)).devices) {
          targets.add((user, device, type));
        }
      } on Exception catch (error) {
        if (!group) rethrow;
        failure ??= error;
      }
    }
    if (copyToOwnDevices) {
      for (final device in (await _keys.keysFor(userId)).devices) {
        if (device.deviceId != _cipher.identity.deviceId) targets.add((userId, device, '${type}_copy'));
      }
    }
    if (trackingId != null && targets.isNotEmpty) {
      final current = {for (final (user, device, _) in targets) _deviceKey(user, device.deviceId)};
      final reached = _reached[trackingId] ?? const <String>{};
      _awaiting.putIfAbsent(trackingId, () => {...current})
        ..retainAll(current)
        ..addAll(current.difference(reached));
      _schedulePersist();
    }
    final awaiting = trackingId == null ? null : _awaiting[trackingId];
    var sent = false;
    for (final (user, device, kind) in targets) {
      if (awaiting != null && !awaiting.contains(_deviceKey(user, device.deviceId))) continue;
      if (linkOpen != null && !linkOpen!(user, device.deviceId)) {
        wake?.call(user, device.deviceId, kind, retry: retry);
        continue;
      }
      final delivered = _transport.send(
        kind,
        targetId: user,
        targetDeviceId: device.deviceId,
        payload: await _cipher.encrypt(user, device, payload, forwardSecret: true),
      );
      if (user != userId) sent = delivered || sent;
    }
    if (trackingId != null) _settle(trackingId);
    if (failure != null && targets.isEmpty) throw failure;
    return sent;
  }

  void _acknowledge(String trackingId, RealtimeEvent event) {
    final awaiting = _awaiting[trackingId];
    final device = _deviceKey(event.senderId, event.senderDeviceId);
    if (awaiting == null || !awaiting.remove(device)) return;
    _reached.putIfAbsent(trackingId, () => {}).add(device);
    _settle(trackingId);
    _schedulePersist();
  }

  void _settle(String trackingId) {
    if (_awaiting[trackingId]?.isNotEmpty ?? false) return;
    _awaiting.remove(trackingId);
    _reached.remove(trackingId);
    _operations.remove(trackingId);
  }

  Future<void> _deliver(String peerId, ChatMessage message, {bool retry = false}) async {
    if (!_transport.isConnected) return;
    try {
      final sent = await _broadcast(
        peerId,
        'message',
        {
          'id': message.id,
          'text': message.text,
          'sent_at': message.sentAt,
          'conversation': peerId,
          if (message.attachment != null) 'attachment': message.attachment!.toJson(),
          if (message.replyTo != null) 'reply_to': message.replyTo!.toJson(),
          if (message.forwarded) 'forwarded': true,
          if (message.viewOnce) 'view_once': true,
          if (message.content case final PollContent poll) 'content': poll.toWire() else if (message.content != null) 'content': message.content!.toJson(),
        },
        copyToOwnDevices: !message.viewOnce,
        trackingId: message.id,
        retry: retry,
      );
      if (sent && message.status == DeliveryStatus.pending) _updateStatus(peerId, message.id, DeliveryStatus.sent);
    } on IdentityChangedException catch (error) {
      _identityWarnings.add(error.userId);
      _updateStatus(peerId, message.id, DeliveryStatus.failed);
    } on Exception {
      return;
    }
  }

  Future<void> shareProfile(Profile profile, Iterable<String> friendIds) async {
    if (!_transport.isConnected) return;
    for (final friendId in friendIds) {
      try {
        await _broadcast(friendId, 'profile', {'profile': profile.toJson()}, copyToOwnDevices: false);
      } on Exception {
        continue;
      }
    }
  }

  Future<String> sealRequestNote(String targetId, String note) async {
    final keys = await _keys.keysFor(targetId, refresh: true);
    return jsonEncode({
      'v': 1,
      'sender_device': _cipher.identity.deviceId,
      'devices': {
        for (final device in keys.devices) device.deviceId: await _cipher.encrypt(targetId, device, {'kind': 'friend_note', 'note': note}),
      },
    });
  }

  Future<String?> openRequestNote(String senderId, String sealed) async {
    try {
      final envelope = jsonDecode(sealed);
      if (envelope is! Map || envelope['v'] != 1) return null;
      final senderDevice = envelope['sender_device'];
      final devices = envelope['devices'];
      if (senderDevice is! String || devices is! Map) return null;
      final sender = await _keys.device(senderId, senderDevice);
      if (sender == null) return null;
      final body = await _cipher.decrypt(senderId, sender, devices[_cipher.identity.deviceId]);
      final note = body?['note'];
      return body?['kind'] == 'friend_note' && note is String ? note : null;
    } on FormatException {
      return null;
    } on Exception {
      return null;
    }
  }

  Future<void> _meet(Object? user) async {
    if (user is! String || user.isEmpty || user == userId) return;
    try {
      await _keys.keysFor(user, refresh: true);
    } on Exception {
      return;
    }
    _transport.reach(user);
    await _flushOutbox();
  }

  Iterable<String> get _waitingRecipients sync* {
    final seen = <String>{};
    for (final entry in _conversations.entries) {
      if (entry.key == userId) continue;
      final waiting = entry.value.any(
        (message) => message.senderId == userId && (message.status == DeliveryStatus.pending || _awaiting.containsKey(message.id)),
      );
      if (!waiting) continue;
      for (final user in _recipients(entry.key)) {
        if (seen.add(user)) yield user;
      }
    }
  }

  static const backgroundRetryEvery = Duration(minutes: 3);
  DateTime _lastRetry = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _retryWaiting() async {
    if (!_transport.isConnected) return;
    final now = DateTime.now();
    if (idle && now.difference(_lastRetry) < backgroundRetryEvery) return;
    _lastRetry = now;
    for (final user in _readOwed.keys.toList()) {
      _transport.reach(user, retry: true);
      _flushReads(user);
    }
    final waiting = _waitingRecipients.toList();
    if (waiting.isEmpty && _operations.isEmpty) return;
    for (final user in waiting) {
      _transport.reach(user, retry: true);
    }
    await _flushOutbox();
  }

  Future<void> _flushOutbox() {
    final running = _flushing;
    if (running != null) {
      _flushAgain = true;
      return running;
    }
    return _flushing = () async {
      do {
        _flushAgain = false;
        await _flushAll();
      } while (_flushAgain && !_disposed);
    }().whenComplete(() => _flushing = null);
  }

  Future<void> _flushAll() async {
    for (final entry in _conversations.entries.toList()) {
      for (final message in entry.value.toList()) {
        final unsettled = message.status == DeliveryStatus.pending || message.status == DeliveryStatus.sent || _awaiting.containsKey(message.id);
        if (message.senderId == userId && entry.key != userId && unsettled) {
          await _deliver(entry.key, message, retry: true);
        }
      }
    }
    final at = now().millisecondsSinceEpoch;
    for (final operation in _operations.values.toList()) {
      final expires = operation.body['expires_at'];
      if (expires is int && expires < at) {
        _operations.remove(operation.id);
        _awaiting.remove(operation.id);
        _schedulePersist();
        continue;
      }
      await _deliverOperation(operation, retry: true);
    }
  }

  String? _conversationOf(String messageId) {
    for (final entry in _conversations.entries) {
      if (GroupState.isGroupId(entry.key) && entry.value.any((message) => message.id == messageId && message.senderId == userId)) return entry.key;
    }
    return null;
  }

  String? _conversationFor(RealtimeEvent event, Map<String, dynamic> body, {required bool copy}) {
    if (copy) {
      final conversation = body['conversation'];
      if (conversation is! String || conversation.isEmpty) return null;
      if (GroupState.isGroupId(conversation) && !_groups.containsKey(conversation)) return null;
      return conversation;
    }
    final group = body['group'];
    if (group == null) return event.senderId;
    if (group is! String || !inGroup(group) || !_groups[group]!.canSend(event.senderId)) return null;
    return group;
  }

  final Map<String, Map<String, (int, DateTime?)>> _readOwed = {};
  static const maxOwedReads = 500;
  static const maxReadAttempts = 5;
  static const readResendAfter = Duration(minutes: 1);

  void _sendRead(String peerId, Iterable<String> ids, {bool newLink = false}) {
    final owed = _readOwed.putIfAbsent(peerId, () => <String, (int, DateTime?)>{});
    for (final id in ids) {
      owed.putIfAbsent(id, () => (0, null));
    }
    while (owed.length > maxOwedReads) {
      owed.remove(owed.keys.first);
    }
    final at = DateTime.now();
    final due = [
      for (final MapEntry(key: id, value: (_, sent)) in owed.entries)
        if (newLink || sent == null || at.difference(sent) >= readResendAfter) id,
    ];
    if (due.isNotEmpty && _transport.send('message_read', targetId: peerId, payload: {'ids': due})) {
      for (final id in due) {
        owed[id] = (owed[id]!.$1 + 1, at);
      }
      owed.removeWhere((_, entry) => entry.$1 >= maxReadAttempts);
    }
    if (owed.isEmpty) _readOwed.remove(peerId);
  }

  void _readAcknowledged(String peerId, Object? ids) {
    final owed = _readOwed[peerId];
    if (owed == null || ids is! List) return;
    for (final id in ids.whereType<String>()) {
      owed.remove(id);
    }
    if (owed.isEmpty) _readOwed.remove(peerId);
  }

  void _flushReads(String peerId, {bool newLink = false}) {
    if (_readOwed.containsKey(peerId)) _sendRead(peerId, const [], newLink: newLink);
  }

  List<String> _markRead(String peerId) {
    final list = _conversations[peerId];
    if (list == null) return const [];
    final ids = <String>[];
    for (var index = 0; index < list.length; index++) {
      final message = list[index];
      if (message.senderId != userId && message.status != DeliveryStatus.read) {
        list[index] = message.withStatus(DeliveryStatus.read);
        ids.add(message.id);
      }
    }
    if (ids.isEmpty) return ids;
    _schedulePersist();
    if (readReceipts && peerId != userId && !GroupState.isGroupId(peerId)) _sendRead(peerId, ids);
    return ids;
  }

  Future<void> retry(String peerId, String messageId) async {
    final message = _conversations[peerId]?.where((m) => m.id == messageId).firstOrNull;
    if (message == null) return;
    _updateStatus(peerId, messageId, DeliveryStatus.pending);
    await _deliver(peerId, message.withStatus(DeliveryStatus.pending));
  }

  Future<void> trustIdentity(String peerId) async {
    await _keys.trustCurrentIdentity(peerId);
    _identityWarnings.remove(peerId);
    _emit();
    unawaited(_flushOutbox());
  }

  bool setPinned(Iterable<String> peerIds, bool pinned) {
    var refused = false;
    for (final peerId in peerIds) {
      if (!pinned) {
        _pinned.remove(peerId);
      } else if (!_pinned.contains(peerId)) {
        if (_pinned.length >= maxPinned) {
          refused = true;
          continue;
        }
        _pinned.add(peerId);
      }
    }
    _changed();
    return !refused;
  }

  void setArchived(Iterable<String> peerIds, bool archived) {
    for (final peerId in peerIds) {
      if (archived) {
        _archived.add(peerId);
        _pinned.remove(peerId);
      } else {
        _archived.remove(peerId);
      }
    }
    _changed();
  }

  (int conversations, int messages, int skipped) restore(Map<String, List<ChatMessage>> conversations, Map<String, String> nicknames) {
    var restored = 0;
    var skipped = 0;
    final touched = <String>{};
    for (final entry in conversations.entries) {
      if (entry.key == userId) {
        skipped += entry.value.length;
        continue;
      }
      final list = _conversations.putIfAbsent(entry.key, () => []);
      final known = {for (final message in list) message.id};
      for (final message in entry.value) {
        if (message.deleted || message.viewOnce) {
          skipped++;
          continue;
        }
        if (!known.add(message.id)) {
          final index = list.indexWhere((existing) => existing.id == message.id);
          if (message.attachment != null && index >= 0 && list[index].attachment == null) {
            list[index] = message.withStatus(list[index].status);
            touched.add(entry.key);
          } else {
            skipped++;
          }
          continue;
        }
        final mine = message.senderId == userId;
        final status = mine ? (message.status == DeliveryStatus.read ? DeliveryStatus.read : DeliveryStatus.delivered) : DeliveryStatus.read;
        list.add(message.withStatus(status));
        restored++;
        touched.add(entry.key);
      }
      if (list.isEmpty) {
        _conversations.remove(entry.key);
      } else {
        list.sort((a, b) => a.sentAt.compareTo(b.sentAt));
      }
    }
    for (final entry in nicknames.entries) {
      final clean = Nickname.clean(entry.value);
      if (clean.isNotEmpty && entry.key != userId) _nicknames.putIfAbsent(entry.key, () => clean);
    }
    _changed();
    return (touched.length, restored, skipped);
  }

  int importWhatsApp(String peerId, WhatsAppChat chat) {
    final list = _conversations.putIfAbsent(peerId, () => []);
    final known = {for (final message in list) message.id};
    var imported = 0;
    for (final msg in chat.messages) {
      final id = 'whatsapp_${msg.timestamp.microsecondsSinceEpoch}_$imported';
      if (!known.add(id)) continue;
      list.add(
        ChatMessage(
          id: id,
          text: msg.text,
          sentAt: msg.timestamp.millisecondsSinceEpoch,
          senderId: msg.sender == 'You' ? userId : peerId,
          status: DeliveryStatus.read,
        ),
      );
      imported++;
    }
    list.sort((a, b) => a.sentAt.compareTo(b.sentAt));
    _changed();
    return imported;
  }

  static const syncDigestChunk = 1500;
  static const syncIdsChunk = 3000;
  static const syncBatchBytes = 150 << 10;
  static const syncHighWater = 256 << 10;

  static String syncHash(Iterable<String> ids) => sha256.convert(utf8.encode((ids.toList()..sort()).join('\n'))).toString().substring(0, 16);

  Map<String, List<ChatMessage>> get _syncable => {
    for (final entry in _conversations.entries)
      if (entry.key != userId)
        entry.key: [
          for (final message in entry.value)
            if (!message.viewOnce) message,
        ],
  };

  void _queueSync(String device, Future<void> Function(String device) task) {
    _syncQueue[device] = (_syncQueue[device] ?? Future.value()).then((_) => task(device)).catchError((Object _) {});
  }

  void _queuePeerSync(String user, String device, Future<void> Function() task) {
    final key = _deviceKey(user, device);
    _syncQueue[key] = (_syncQueue[key] ?? Future.value()).then((_) => task()).catchError((Object _) {});
  }

  Future<bool> _sendOwn(String device, String type, Map<String, dynamic> body) => _sendTo(userId, device, type, body);

  Future<bool> _sendTo(String user, String device, String type, Map<String, dynamic> body) async {
    final target = await _keys.device(user, device);
    if (target == null) return false;
    var waited = 0;
    while ((backlog?.call(user, device) ?? 0) > syncHighWater) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      if ((waited += 25) > 30000) return false;
    }
    return _transport.send(type, targetId: user, targetDeviceId: device, payload: await _cipher.encrypt(user, target, body));
  }

  List<ChatMessage> _sharedWith(String friend) => [
    for (final message in _conversations[friend] ?? const <ChatMessage>[])
      if (!message.viewOnce) message,
  ];

  Future<void> _sendPeerDigest(String friend, String device) async {
    await _sendTo(friend, device, 'peer_sync_digest', {'hash': syncHash(_sharedWith(friend).map((message) => message.id))});
  }

  Future<void> _sendPeerIds(String friend, String device) async {
    final ids = [for (final message in _sharedWith(friend)) message.id];
    var start = 0;
    do {
      final last = start + syncIdsChunk >= ids.length;
      if (!await _sendTo(friend, device, 'peer_sync_ids', {'ids': ids.skip(start).take(syncIdsChunk).toList(), 'final': last})) return;
      start += syncIdsChunk;
    } while (start < ids.length);
  }

  Future<void> _sendPeerMissing(String friend, String device, Set<String> theirs) async {
    var batch = <Map<String, dynamic>>[];
    var size = 0;
    Future<bool> flush() async {
      if (batch.isEmpty) return true;
      final sent = await _sendTo(friend, device, 'peer_sync_messages', {'messages': batch});
      batch = [];
      size = 0;
      return sent;
    }

    for (final message in _sharedWith(friend)) {
      if (message.senderId != userId || message.deleted || theirs.contains(message.id)) continue;
      final json = message.toJson();
      final length = jsonEncode(json).length;
      if (length > syncBatchBytes) continue;
      if (size + length > syncBatchBytes && !await flush()) return;
      batch.add(json);
      size += length;
    }
    await flush();
  }

  Future<void> _receivePeerSync(RealtimeEvent event) async {
    final friend = event.senderId;
    final device = event.senderDeviceId;
    if (friend == userId || !_validPeer(friend) || GroupState.isGroupId(friend) || device.isEmpty) return;
    final body = await _open(event);
    if (body == null) return;
    switch (event.type) {
      case 'peer_sync_digest':
        final hash = body['hash'];
        if (hash is! String || hash == syncHash(_sharedWith(friend).map((message) => message.id))) return;
        _queuePeerSync(friend, device, () => _sendPeerIds(friend, device));
      case 'peer_sync_ids':
        final ids = body['ids'];
        if (ids is! List || ids.length > syncIdsChunk) return;
        final key = _deviceKey(friend, device);
        final pending = (_syncIds[key] ??= {})[friend] ??= [];
        pending.addAll(ids.whereType<String>().where((id) => id.isNotEmpty && id.length <= 64));
        if (pending.length > maxSyncIds) {
          _syncIds.remove(key);
          return;
        }
        if (body['final'] != true) return;
        final theirs = _syncIds.remove(key)![friend]!.toSet();
        _queuePeerSync(friend, device, () => _sendPeerMissing(friend, device, theirs));
      case 'peer_sync_messages':
        final raw = body['messages'];
        if (raw is! List || raw.length > maxSyncBatch) return;
        final messages = [
          for (final item in raw)
            if (item is Map<String, dynamic>)
              if (ChatMessage.fromJson(item) case final message?
                  when message.senderId == friend && !message.viewOnce && message.text.length <= maxTextLength && message.id.length <= 64)
                message,
        ];
        if (messages.isNotEmpty) restore({friend: messages}, const {});
    }
  }

  Future<void> _sendDigest(String device) async {
    final digest = [for (final entry in _syncable.entries) (entry.key, syncHash(entry.value.map((message) => message.id)))];
    for (var start = 0; start < digest.length; start += syncDigestChunk) {
      final chats = {for (final (peer, hash) in digest.skip(start).take(syncDigestChunk)) peer: hash};
      if (!await _sendOwn(device, 'sync_digest', {'chats': chats})) return;
    }
  }

  Future<void> _sendIds(String device, Iterable<String> peers) async {
    final chats = _syncable;
    for (final peer in peers) {
      final ids = [for (final message in chats[peer] ?? const <ChatMessage>[]) message.id];
      var start = 0;
      do {
        final last = start + syncIdsChunk >= ids.length;
        if (!await _sendOwn(device, 'sync_ids', {'peer': peer, 'ids': ids.skip(start).take(syncIdsChunk).toList(), 'final': last})) return;
        start += syncIdsChunk;
      } while (start < ids.length);
    }
  }

  Future<void> _sendMissing(String device, String peer, Set<String> theirs) async {
    final missing = [
      for (final message in _syncable[peer] ?? const <ChatMessage>[])
        if (!theirs.contains(message.id)) message.toJson(),
    ];
    var batch = <Map<String, dynamic>>[];
    var size = 0;
    Future<bool> flush() async {
      if (batch.isEmpty) return true;
      final sent = await _sendOwn(device, 'sync_messages', {'peer': peer, 'messages': batch});
      batch = [];
      size = 0;
      return sent;
    }

    for (final message in missing) {
      final length = jsonEncode(message).length;
      if (length > syncBatchBytes) continue;
      if (size + length > syncBatchBytes && !await flush()) return;
      batch.add(message);
      size += length;
    }
    await flush();
  }

  Future<void> _receiveSync(RealtimeEvent event) async {
    if (event.senderId != userId || event.senderDeviceId == _cipher.identity.deviceId) return;
    final body = await _open(event);
    if (body == null) return;
    final device = event.senderDeviceId;
    switch (event.type) {
      case 'sync_digest':
        final chats = body['chats'];
        if (chats is! Map || chats.length > syncDigestChunk) return;
        final mine = _syncable;
        final differing = <String>{
          for (final entry in chats.entries)
            if (entry.key is String &&
                _validPeer(entry.key as String) &&
                entry.value != syncHash((mine[entry.key] ?? const <ChatMessage>[]).map((message) => message.id)))
              entry.key as String,
        };
        if (differing.isNotEmpty) _queueSync(device, (target) => _sendIds(target, differing));
      case 'sync_ids':
        final peer = body['peer'];
        final ids = body['ids'];
        if (peer is! String || !_validPeer(peer) || ids is! List || ids.length > syncIdsChunk) return;
        final pending = (_syncIds[device] ??= {})[peer] ??= [];
        pending.addAll(ids.whereType<String>().where((id) => id.isNotEmpty && id.length <= 64));
        if (pending.length > maxSyncIds) {
          _syncIds[device]!.remove(peer);
          return;
        }
        if (body['final'] != true) return;
        final theirs = _syncIds[device]!.remove(peer)!.toSet();
        _queueSync(device, (target) => _sendMissing(target, peer, theirs));
      case 'sync_messages':
        final peer = body['peer'];
        final raw = body['messages'];
        if (peer is! String || !_validPeer(peer) || raw is! List || raw.length > maxSyncBatch) return;
        final messages = [
          for (final item in raw)
            if (item is Map<String, dynamic>)
              if (ChatMessage.fromJson(item) case final message?
                  when (message.senderId == userId || message.senderId == peer) &&
                      !message.viewOnce &&
                      message.text.length <= maxTextLength &&
                      message.id.length <= 64)
                message,
        ];
        if (messages.isNotEmpty) restore({peer: messages}, const {});
    }
  }

  static const maxSyncIds = 500000;
  static const maxSyncBatch = 4000;

  bool _validPeer(String peer) => peer.isNotEmpty && peer.length <= 64 && peer != userId;

  List<Attachment> pruneMessages(DateTime cutoff, {Set<String> keep = const {}}) {
    final limit = cutoff.millisecondsSinceEpoch;
    final removed = <Attachment>[];
    final before = _conversations.values.fold(0, (sum, messages) => sum + messages.length);
    for (final entry in _conversations.entries) {
      entry.value.removeWhere((message) {
        final attachment = message.attachment;
        final old = message.sentAt < limit && (attachment == null || !keep.contains(attachment.blobId));
        if (old && attachment != null) removed.add(attachment);
        return old;
      });
    }
    _conversations.removeWhere((_, messages) => messages.isEmpty);
    if (_conversations.values.fold(0, (sum, messages) => sum + messages.length) != before) _changed();
    return removed;
  }

  Set<String> protectedBlobs(DateTime recentSince) {
    final since = recentSince.millisecondsSinceEpoch;
    return {
      for (final messages in _conversations.values)
        for (final message in messages)
          if (message.attachment != null && message.senderId == userId && ((message.viewOnce && !message.viewed) || message.sentAt >= since))
            message.attachment!.blobId,
    };
  }

  static String newGroupId() => '${GroupState.prefix}${Kdf.randomBytes(12).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}';

  Future<GroupState> _sign(GroupState state) async {
    final draft = state.unsigned(userId, _cipher.identity.deviceId);
    return draft.signedBy(userId, _cipher.identity.deviceId, await _cipher.identity.sign(draft.signedBytes()));
  }

  Future<bool> _verify(GroupState state) async {
    try {
      final device = await _keys.device(state.signer, state.signerDevice);
      if (device == null || state.signature.isEmpty) return false;
      return await DeviceIdentity.verify(device.signingKey, state.unsigned(state.signer, state.signerDevice).signedBytes(), state.signature);
    } on Exception {
      return false;
    }
  }

  void _adopt(GroupState state) {
    final previous = _groups[state.id];
    _groups[state.id] = state;
    if (previous == null || (!previous.isMember(userId) && state.isMember(userId))) _groupSince[state.id] = now().millisecondsSinceEpoch;
    if (state.isMember(userId)) _leftGroups.remove(state.id);
    final added = {
      for (final member in state.members)
        if (member != userId && !(previous?.isMember(member) ?? false)) member,
    };
    if (added.isNotEmpty && state.isMember(userId)) onGroupMembers?.call(added);
    _changed();
  }

  Future<void> _sendGroupState(GroupState state, String user, {String device = ''}) async {
    final targets = device.isEmpty ? (await _keys.keysFor(user)).devices : [?await _keys.device(user, device)];
    for (final target in targets) {
      if (user == userId && target.deviceId == _cipher.identity.deviceId) continue;
      _transport.send('group_state', targetId: user, targetDeviceId: target.deviceId, payload: await _cipher.encrypt(user, target, {'state': state.toJson()}));
    }
  }

  Future<void> _publishGroup(GroupState state, {Iterable<String> extra = const []}) async {
    for (final user in {...state.members, ...extra, userId}) {
      try {
        await _sendGroupState(state, user);
      } on Exception {
        continue;
      }
    }
  }

  Future<void> _shareGroupsWith(String user, String device) async {
    for (final group in _groups.values) {
      if (group.signature.isEmpty) continue;
      if (!group.isMember(user) && user != userId) continue;
      if (!inGroup(group.id) && user != userId) continue;
      try {
        await _sendGroupState(group, user, device: device);
      } on Exception {
        continue;
      }
    }
  }

  Future<GroupState?> createGroup(String name, Iterable<String> members, {String photo = ''}) async {
    final clean = GroupState.cleanName(name);
    final everyone = {userId, ...members};
    if (clean.isEmpty || everyone.length < 2 || everyone.length > GroupState.maxMembers || photo.length > GroupState.maxPhotoLength) return null;
    final state = await _sign(GroupState(id: newGroupId(), name: clean, creator: userId, members: everyone, admins: [userId], version: 1, photo: photo));
    _adopt(state);
    await _publishGroup(state);
    return state;
  }

  Future<GroupState?> updateGroup(String groupId, GroupState Function(GroupState current) change, {Iterable<String> notify = const []}) async {
    final current = _groups[groupId];
    if (current == null || !current.isAdmin(userId) || current.ended || !inGroup(groupId)) return null;
    final signed = await _sign(change(current));
    if (GroupState.rejection(current: current, next: signed, signatureValid: true) != null) return null;
    _adopt(signed);
    await _publishGroup(signed, extra: {...current.members, ...notify});
    return signed;
  }

  Future<bool> leaveGroup(String groupId, {String? heir}) async {
    final group = _groups[groupId];
    if (group == null || !inGroup(groupId)) return false;
    final others = group.members.where((member) => member != userId).toList();
    if (group.isAdmin(userId)) {
      final admins = group.admins.where((admin) => admin != userId).toSet();
      if (admins.isEmpty) {
        if (heir == null || !others.contains(heir)) return false;
        admins.add(heir);
      }
      final updated = await updateGroup(groupId, (current) => current.next(members: others, admins: admins));
      if (updated == null) return false;
    } else {
      for (final admin in group.admins) {
        try {
          for (final device in (await _keys.keysFor(admin)).devices) {
            _transport.send('group_leave', targetId: admin, targetDeviceId: device.deviceId, payload: await _cipher.encrypt(admin, device, {'group': groupId}));
          }
        } on Exception {
          continue;
        }
      }
    }
    _leftGroups.add(groupId);
    _changed();
    return true;
  }

  Future<void> _receiveGroupState(RealtimeEvent event) async {
    final body = await _open(event);
    final next = GroupState.fromJson(body?['state']);
    if (next == null) return;
    final current = _groups[next.id];
    if (current != null && next.version <= current.version) return;
    if (current == null && !next.isMember(userId)) return;
    if (current != null && !current.isMember(userId) && !next.isMember(userId)) return;
    if (GroupState.rejection(current: current, next: next, signatureValid: await _verify(next)) != null) return;
    final latest = _groups[next.id];
    if (latest != null && next.version <= latest.version) return;
    _adopt(next);
  }

  Future<void> _receiveGroupLeave(RealtimeEvent event) async {
    final body = await _open(event);
    final groupId = body?['group'];
    if (groupId is! String) return;
    final group = _groups[groupId];
    if (group == null || !group.isAdmin(userId) || !group.isMember(event.senderId) || event.senderId == userId) return;
    await updateGroup(
      groupId,
      (current) =>
          current.next(members: current.members.where((member) => member != event.senderId), admins: current.admins.where((admin) => admin != event.senderId)),
      notify: [event.senderId],
    );
  }

  void recordCall(CallRecord record) {
    _calls.insert(0, record);
    if (_calls.length > CallRecord.maxRecords) _calls.removeRange(CallRecord.maxRecords, _calls.length);
    _changed();
  }

  void markCallsSeen() {
    if (_calls.isEmpty || _calls.first.seen) return;
    for (var index = 0; index < _calls.length && !_calls[index].seen; index++) {
      _calls[index] = _calls[index].asSeen();
    }
    _changed();
  }

  void deleteCall(int index) {
    if (index < 0 || index >= _calls.length) return;
    _calls.removeAt(index);
    _changed();
  }

  void clearCalls() {
    if (_calls.isEmpty) return;
    _calls.clear();
    _changed();
  }

  void setNickname(String userId, String nickname) {
    final clean = Nickname.clean(nickname);
    if (clean.isEmpty) {
      if (_nicknames.remove(userId) == null) return;
    } else {
      if (_nicknames[userId] == clean) return;
      _nicknames[userId] = clean;
    }
    _changed();
  }

  void mute(String userId, {required bool messages, required bool calls, Duration? duration}) {
    if (!messages && !calls) {
      unmute(userId);
      return;
    }
    _mutes[userId] = Mute(messages: messages, calls: calls, until: duration == null ? 0 : now().add(duration).millisecondsSinceEpoch);
    _changed();
  }

  void unmute(String userId) {
    if (_mutes.remove(userId) != null) _changed();
  }

  Mute? muteOf(String userId) {
    final mute = _mutes[userId];
    return mute != null && mute.activeAt(now()) ? mute : null;
  }

  void setEphemeralTimer(String peerId, int? durationSeconds, {bool broadcast = true}) {
    if (durationSeconds == null || durationSeconds <= 0) {
      if (_ephemeralTimers.remove(peerId) == null) return;
    } else {
      if (_ephemeralTimers[peerId] == durationSeconds) return;
      _ephemeralTimers[peerId] = durationSeconds;
    }
    _sweepEphemeral();
    _changed();
    if (broadcast) {
      unawaited(_operate(peerId, 'ephemeral_timer', {'duration': durationSeconds}));
    }
  }

  void _sweepEphemeral() {
    final at = now().millisecondsSinceEpoch;
    for (final entry in _ephemeralTimers.entries) {
      final peerId = entry.key;
      final durationMs = entry.value * 1000;
      final messages = _conversations[peerId];
      if (messages == null || messages.isEmpty) continue;
      for (final msg in messages) {
        if (!msg.deleted && at - msg.sentAt >= durationMs) {
          _replace(peerId, msg.id, (m) => m.copyWith(deleted: true));
          if (msg.senderId == userId) {
            unawaited(_operate(peerId, 'message_delete', {'message_id': msg.id}));
          }
        }
      }
    }
  }

  void deleteConversations(Iterable<String> peerIds) {
    for (final peerId in peerIds) {
      _conversations.remove(peerId);
      _pinned.remove(peerId);
      _archived.remove(peerId);
      _unread.remove(peerId);
    }
    _changed();
  }

  void deleteMessage(String peerId, String messageId) {
    final list = _conversations[peerId];
    if (list == null) return;
    list.removeWhere((message) => message.id == messageId);
    _changed();
  }

  void setPresence(PresenceStatus status) => _transport.setPresence(status.wire);

  Future<void> _onEvent(RealtimeEvent event) async {
    switch (event.type) {
      case 'message' || 'message_copy':
        await _receive(event);
      case 'group_state':
        await _receiveGroupState(event);
      case 'group_leave':
        await _receiveGroupLeave(event);
      case readSyncType:
        await _receiveReadSync(event);
      case 'peer_sync_digest' || 'peer_sync_ids' || 'peer_sync_messages':
        await _receivePeerSync(event);
      case 'sync_digest' || 'sync_ids' || 'sync_messages':
        await _receiveSync(event);
      case 'profile':
        await _receiveProfile(event);
      case 'reaction' ||
          'reaction_copy' ||
          'message_edit' ||
          'message_edit_copy' ||
          'message_delete' ||
          'message_delete_copy' ||
          'ephemeral_timer' ||
          'ephemeral_timer_copy' ||
          'once_viewed' ||
          'poll_vote' ||
          'poll_vote_copy' ||
          'location_update' ||
          'location_update_copy':
        await _receiveOperation(event);
      case ratchetResetType:
        await _receiveRatchetReset(event);
      case 'op_ack':
        final id = event.data['op'];
        if (id is String && _operations.containsKey(id)) _acknowledge(id, event);
      case 'message_ack':
        final id = event.data['id'];
        if (id is String) {
          _acknowledge(id, event);
          if (event.senderId != userId) _updateStatus(_conversationOf(id) ?? event.senderId, id, DeliveryStatus.delivered);
        }
      case 'message_read':
        final ids = event.data['ids'];
        if (ids is List) {
          final known = ids.whereType<String>().take(maxOwedReads).toList();
          for (final id in known) {
            _updateStatus(event.senderId, id, DeliveryStatus.read);
          }
          if (event.senderId != userId) {
            _transport.send('message_read_ack', targetId: event.senderId, targetDeviceId: event.senderDeviceId, payload: {'ids': known});
          }
        }
      case 'message_read_ack':
        _readAcknowledged(event.senderId, event.data['ids']);
      case 'peer_fallback':
        unawaited(_flushOutbox());
      case 'peer_ready':
        if (event.senderId == userId && event.senderDeviceId != _cipher.identity.deviceId) {
          _queueSync(event.senderDeviceId, _sendDigest);
          unawaited(_flushReadShares(event.senderDeviceId));
        }
        if (event.senderId != userId) _flushReads(event.senderId, newLink: true);
        if (event.senderId != userId && event.senderDeviceId.isNotEmpty) {
          _queuePeerSync(event.senderId, event.senderDeviceId, () => _sendPeerDigest(event.senderId, event.senderDeviceId));
        }
        unawaited(_shareGroupsWith(event.senderId, event.senderDeviceId));
        unawaited(_flushOutbox());
        if (event.senderId != userId) _contactsOnline.add(event.senderId);
      case 'presence':
        final user = event.data['user_id'];
        if (user is String) {
          final status = PresenceStatus.fromWire(event.data['status'] as String?);
          final cameOnline = status.isReachable && !(_presence[user]?.isReachable ?? false);
          _presence[user] = status;
          if (cameOnline) _transport.reach(user);
          _emit();
        }
      case 'presence_snapshot':
        final statuses = event.data['statuses'];
        if (statuses is Map) {
          _presence
            ..clear()
            ..addAll(statuses.map((key, value) => MapEntry(key as String, PresenceStatus.fromWire(value as String?))));
          for (final entry in _presence.entries) {
            if (entry.value.isReachable) _transport.reach(entry.key);
          }
          _emit();
        }
      case 'pending_hints':
        final hints = event.payload;
        if (hints is List) {
          for (final hint in hints.whereType<Map<String, dynamic>>()) {
            final sender = hint['sender_id'];
            final count = ((hint['count'] as num?)?.toInt() ?? 1).clamp(1, 999);
            if (sender is! String || sender.isEmpty) continue;
            if (hint['kind'] == 'message') {
              if (_viewing(sender)) continue;
              _unread[sender] = (_unread[sender] ?? 0) + count;
              _hinted[sender] = (_hinted[sender] ?? 0) + count;
            } else if (hint['kind'] == 'call' || hint['kind'] == 'video_call') {
              final updated = hint['updated_at'];
              final at = updated is num && updated > 0 ? updated.toInt() * 1000 : now().millisecondsSinceEpoch;
              recordCall(
                CallRecord(
                  peerId: sender,
                  outgoing: false,
                  kind: hint['kind'] == 'video_call' ? CallKind.video : CallKind.voice,
                  result: CallResult.missed,
                  at: at,
                  count: count,
                ),
              );
            }
          }
          _changed();
        }
      case 'friend_accepted':
        _transport.send('sync_presence');
        _signals.add(ChatSignal.friendsChanged);
        await _meet(event.data['user_id']);
      case 'friend_removed':
        _transport.send('sync_presence');
        _signals.add(ChatSignal.friendsChanged);
      case 'friend_request':
        _signals.add(ChatSignal.friendsChanged);
        await _meet(event.data['user_id']);
      case 'friend_updated':
        _signals.add(ChatSignal.friendsChanged);
      case 'profile_updated':
        _signals.add(ChatSignal.profileChanged);
      default:
        final copy = event.type.endsWith('_copy');
        final handler = _extensions[copy ? event.type.substring(0, event.type.length - 5) : event.type];
        if (handler != null) await _receiveExtension(event, handler, copy: copy);
    }
  }

  Future<Map<String, dynamic>?> _open(RealtimeEvent event) async {
    if (event.type.endsWith('_copy') && event.senderId != userId) return null;
    final PublicDevice? sender;
    try {
      sender = await _keys.device(event.senderId, event.senderDeviceId);
    } on IdentityChangedException catch (error) {
      _identityWarnings.add(error.userId);
      _emit();
      return null;
    } on Exception {
      return null;
    }
    if (sender == null) return null;
    final body = await _cipher.decrypt(event.senderId, sender, event.payload);
    final key = _deviceKey(event.senderId, sender.deviceId);
    if (body != null) {
      _undecryptable.remove(key);
      return body;
    }
    if (await _cipher.lostSession(event.senderId, event.payload) || _keepsFailing(key, event.payload)) await _requestRatchetReset(event.senderId, sender);
    return null;
  }

  static const undecryptableWindow = Duration(minutes: 2);
  final _undecryptable = <String, List<DateTime>>{};

  bool _keepsFailing(String key, Object? payload) {
    if (payload is! Map || payload['v'] != 2) return false;
    final at = now();
    final failures = (_undecryptable[key] ?? const <DateTime>[]).where((time) => at.difference(time) < undecryptableWindow).toList()..add(at);
    _undecryptable[key] = failures;
    return failures.length >= 2;
  }

  Future<void> _requestRatchetReset(String user, PublicDevice device) async {
    final key = _deviceKey(user, device.deviceId);
    final at = now();
    final last = _ratchetResets[key];
    if (last != null && at.difference(last) < ratchetResetInterval) return;
    _ratchetResets[key] = at;
    _transport.send(
      ratchetResetType,
      targetId: user,
      targetDeviceId: device.deviceId,
      payload: await _cipher.encrypt(user, device, {'to': device.deviceId, 'at': at.millisecondsSinceEpoch}),
    );
  }

  Future<void> _receiveRatchetReset(RealtimeEvent event) async {
    final body = await _open(event);
    final at = body?['at'];
    if (body == null || body['to'] != _cipher.identity.deviceId || at is! int) return;
    if ((now().millisecondsSinceEpoch - at).abs() > ratchetResetMaxAge.inMilliseconds) return;
    await _cipher.resetSession(event.senderId, event.senderDeviceId);
    await _flushOutbox();
  }

  Future<void> _receiveProfile(RealtimeEvent event) async {
    if (event.senderId == userId) return;
    final profile = Profile.fromJson((await _open(event))?['profile']);
    if (profile == null) return;
    final known = _profiles[event.senderId];
    if (known != null && known.updatedAt >= profile.updatedAt) return;
    _profiles[event.senderId] = profile;
    _changed();
  }

  Future<void> _receiveOperation(RealtimeEvent event) async {
    final copy = event.type.endsWith('_copy');
    final type = copy ? event.type.substring(0, event.type.length - 5) : event.type;
    final body = await _open(event);
    if (body == null) return;
    final operationId = body['op'];
    final messageId = body['message_id'];
    final peer = _conversationFor(event, body, copy: copy);
    if (operationId is! String || peer == null) return;
    void acknowledge() => _transport.send('op_ack', targetId: event.senderId, targetDeviceId: event.senderDeviceId, payload: {'op': operationId});

    if (type == 'ephemeral_timer') {
      final duration = body['duration'];
      if (duration is int || duration == null) {
        setEphemeralTimer(peer, duration as int?, broadcast: false);
      }
      acknowledge();
      return;
    }

    if (messageId is! String) return;

    final target = message(peer, messageId);
    if (target == null) {
      acknowledge();
      return;
    }
    final actor = copy ? userId : event.senderId;
    switch (type) {
      case 'reaction':
        final emoji = body['emoji'];
        final add = body['add'];
        if (emoji is! String || emoji.isEmpty || emoji.length > maxReactionLength || add is! bool || target.deleted) break;
        _replace(peer, messageId, (message) => message.toggleReaction(emoji, actor, add));
      case 'message_edit':
        final text = body['text'];
        final editedAt = body['edited_at'];
        if (target.senderId != actor || target.deleted || text is! String || text.trim().isEmpty || text.length > maxTextLength || editedAt is! num) break;
        if (editedAt.toInt() > target.editedAt) _replace(peer, messageId, (message) => message.copyWith(text: text.trim(), editedAt: editedAt.toInt()));
      case 'message_delete':
        if (target.senderId != actor) break;
        _replace(peer, messageId, (message) => message.copyWith(deleted: true));
      case 'poll_vote':
        final poll = target.content;
        if (poll is! PollContent || target.deleted) break;
        final choices = poll.sanitize(body['choices']);
        if (choices == null) break;
        _replace(peer, messageId, (message) => message.copyWith(content: poll.withVote(actor, choices)));
      case 'location_update':
        final location = target.content;
        final at = body['at'];
        if (target.senderId != actor || target.deleted || location is! LocationContent || at is! int) break;
        final lat = body['lat'];
        final lng = body['lng'];
        final acc = body['acc'];
        final next = location.updated(
          latitude: lat is num ? lat.toDouble() : null,
          longitude: lng is num ? lng.toDouble() : null,
          accuracy: acc is num ? acc.toDouble() : null,
          at: at,
          end: body['end'] == true,
        );
        if (next != null) _replace(peer, messageId, (message) => message.copyWith(content: next));
      case 'once_viewed':
        if (copy || target.senderId != userId || !target.viewOnce || target.viewed) {
          acknowledge();
          return;
        }
        final attachment = target.attachment;
        _replace(peer, messageId, (message) => message.copyWith(viewed: true));
        if (attachment != null) unawaited(onAttachmentReleased?.call(attachment));
      default:
        return;
    }
    acknowledge();
  }

  Future<void> _receive(RealtimeEvent event) async {
    final copy = event.type == 'message_copy';
    final body = await _open(event);
    if (body == null) return;
    final id = body['id'];
    final text = body['text'];
    final sentAt = body['sent_at'];
    final attachment = Attachment.fromJson(body['attachment']);
    final content = switch (MessageContent.fromJson(body['content'])) {
      final PollContent poll => PollContent(question: poll.question, options: poll.options, multiple: poll.multiple),
      final other => other,
    };
    if (id is! String || id.isEmpty || id.length > 64 || text is! String || text.length > maxTextLength || sentAt is! num) return;
    if (text.trim().isEmpty && attachment == null && content == null) return;
    if ((content?.needsImage ?? false) && !(attachment?.isImage ?? false)) return;
    final peer = _conversationFor(event, body, copy: copy);
    if (peer == null) {
      final group = body['group'];
      final known = group is String && _groups.containsKey(group);
      if (known) _transport.send('message_ack', targetId: event.senderId, targetDeviceId: event.senderDeviceId, payload: {'id': id});
      return;
    }
    final grouped = GroupState.isGroupId(peer);
    final open = _viewing(peer);
    final status = copy ? DeliveryStatus.sent : (open ? DeliveryStatus.read : DeliveryStatus.delivered);
    final received = ChatMessage(
      id: id,
      text: text,
      sentAt: sentAt.toInt(),
      senderId: event.senderId,
      status: status,
      attachment: attachment,
      replyTo: ReplyReference.fromJson(body['reply_to']),
      forwarded: body['forwarded'] == true,
      viewOnce: body['view_once'] == true && !copy && !grouped,
      content: content,
    );
    final added = _store(peer, received);
    _transport.send('message_ack', targetId: event.senderId, targetDeviceId: event.senderDeviceId, payload: {'id': id});
    if (!added && !copy) _settleHint(peer);
    if (added && !copy) {
      _archived.remove(peer);
      _incoming.add((peer, received));
      final hinted = _hinted[peer] ?? 0;
      if (!open && hinted > 0) {
        _hinted[peer] = hinted - 1;
      } else if (!open) {
        _unread[peer] = (_unread[peer] ?? 0) + 1;
        _schedulePersist();
      } else {
        if (readReceipts && !grouped) _sendRead(event.senderId, [id]);
        unawaited(_shareRead(peer, [id]));
      }
    }
    _emit();
  }

  void _settleHint(String peer) {
    final hinted = _hinted[peer] ?? 0;
    if (hinted <= 0) return;
    _hinted[peer] = hinted - 1;
    final unread = _unread[peer] ?? 0;
    if (unread <= 1) {
      _unread.remove(peer);
    } else {
      _unread[peer] = unread - 1;
    }
    _schedulePersist();
  }

  bool _store(String peerId, ChatMessage message) {
    final list = _conversations.putIfAbsent(peerId, () => []);
    if (list.any((existing) => existing.id == message.id)) return false;
    list
      ..add(message)
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    _changed();
    return true;
  }

  void _updateStatus(String peerId, String messageId, DeliveryStatus status) {
    final list = _conversations[peerId];
    if (list == null) return;
    final index = list.indexWhere((message) => message.id == messageId && message.senderId == userId);
    if (index < 0) return;
    final current = list[index].status;
    if (current == DeliveryStatus.read || (current == DeliveryStatus.delivered && status != DeliveryStatus.read)) return;
    list[index] = list[index].withStatus(status);
    _changed();
  }

  void _changed() {
    _emit();
    _schedulePersist();
  }

  ChatSnapshot get _snapshot => ChatSnapshot(
    conversations: _conversations,
    pinned: _pinned,
    archived: _archived,
    profiles: _profiles,
    unread: _unread,
    operations: _operations.values.toList(),
    awaiting: _awaiting,
    nicknames: _nicknames,
    mutes: {
      for (final entry in _mutes.entries)
        if (entry.value.activeAt(now())) entry.key: entry.value,
    },
    calls: _calls,
    groups: _groups.values.toList(),
    leftGroups: _leftGroups,
    groupSince: _groupSince,
    ephemeral: _ephemeralTimers,
  );

  void _schedulePersist() {
    _persist?.cancel();
    _persist = Timer(const Duration(milliseconds: 400), () => _history.save(_snapshot));
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _sweepTimer?.cancel();
    _retryTimer?.cancel();
    if (_persist?.isActive ?? false) {
      _persist!.cancel();
      await _history.save(_snapshot);
    }
    await _changes.close();
    await _signals.close();
    await _contactsOnline.close();
    await _readElsewhere.close();
    await _incoming.close();
  }
}
