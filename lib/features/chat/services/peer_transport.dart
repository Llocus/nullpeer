import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/peer_link.dart';
import '../../../core/realtime/realtime_client.dart';
import 'key_directory.dart';
import 'message_cipher.dart';

class PeerFrame {
  const PeerFrame({required this.userId, required this.deviceId, this.type = '', this.data = const {}, this.binary});

  final String userId;
  final String deviceId;
  final String type;
  final Map<String, dynamic> data;
  final Uint8List? binary;
}

class _Link {
  _Link(this.userId, this.deviceId, this.sessionId, this.session);

  final String userId;
  final String deviceId;
  final String sessionId;
  final PeerSession session;
  final DateTime startedAt = DateTime.now();
  DateTime lastActive = DateTime.now();
  PeerChannel? channel;
  StreamSubscription<Object>? subscription;

  bool get isOpen => channel?.isOpen ?? false;
}

class PeerTransport implements RealtimeTransport {
  PeerTransport({required this.userId, required this._relay, required this._keys, required this._cipher, required this._connector, required this._ice}) {
    _subscriptions
      ..add(_relay.events.listen(_onRelayEvent))
      ..add(
        _relay.statusChanges.listen((status) {
          if (status != RealtimeStatus.connected || _background) return;
          for (final user in _wanted.toList()) {
            reach(user);
          }
        }),
      );
  }

  static const signalType = 'p2p_signal';
  static const hintType = 'message_hint';
  static const readyType = 'peer_ready';
  static const callRequestType = 'call_request';
  static const controlPrefix = 'blob_';
  static const connectTimeout = Duration(seconds: 30);
  static const helloInterval = Duration(seconds: 8);
  static const signalMaxAge = Duration(minutes: 2);
  static const idleAfter = Duration(seconds: 60);
  static const idleSweep = Duration(seconds: 30);
  static const maxFrameLength = 256 << 10;
  static const contentTypes = {
    'message',
    'message_copy',
    'profile',
    'reaction',
    'reaction_copy',
    'message_edit',
    'message_edit_copy',
    'message_delete',
    'message_delete_copy',
    'ephemeral_timer',
    'ephemeral_timer_copy',
    'poll_vote',
    'poll_vote_copy',
    'location_update',
    'location_update_copy',
    'once_viewed',
    'message_ack',
    'message_read',
    'op_ack',
    'ratchet_reset',
    'sync_digest',
    'sync_ids',
    'sync_messages',
    'peer_sync_digest',
    'peer_sync_ids',
    'peer_sync_messages',
    'group_state',
    'group_leave',
    'story_post',
    'story_post_copy',
    'story_delete',
    'story_delete_copy',
    'story_view',
    'story_view_copy',
    'story_like',
    'story_like_copy',
    'story_sync_request',
    'story_sync_request_copy',
    'sticker_digest',
    'sticker_want',
    'sticker_items',
    'note_digest',
    'note_want',
    'note_items',
    'note_removed',
    'own_profile',
    'activity',
    'gcall_join',
    'gcall_offer',
    'gcall_answer',
    'gcall_leave',
    'gcall_state',
    'gcall_alive',
    'srv_hello',
    'srv_state',
    'srv_want',
    'srv_msgs',
    'srv_msg',
    'srv_key',
    'srv_voice',
    'srv_vsig',
    'srv_sync',
    'call_accept',
    'call_answer',
    'call_decline',
    'call_busy',
    'call_end',
    'call_state',
    'call_handled',
  };

  final String userId;
  final RealtimeTransport _relay;
  final KeyDirectory _keys;
  final MessageCipher _cipher;
  final PeerConnector _connector;
  final Future<IceConfig> Function() _ice;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, _Link> _links = {};
  final Map<String, DateTime> _hellos = {};
  final Set<String> _wanted = {};
  final Set<String> _starting = {};
  final _events = StreamController<RealtimeEvent>.broadcast();
  final _control = StreamController<PeerFrame>.broadcast();
  bool _disposed = false;
  bool _background = false;
  Timer? _idleSweep;

  bool get background => _background;

  set background(bool value) {
    if (_background == value || _disposed) return;
    _background = value;
    _idleSweep?.cancel();
    _idleSweep = null;
    if (value) {
      _idleSweep = Timer.periodic(idleSweep, (_) => unawaited(closeIdle()));
      return;
    }
    for (final user in _wanted.toList()) {
      reach(user);
    }
  }

  int get openLinks => _links.values.where((link) => link.isOpen).length;

  Future<void> closeIdle({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(idleAfter);
    for (final link in _links.values.toList()) {
      if (link.isOpen && link.lastActive.isBefore(cutoff) && link.channel!.bufferedAmount == 0) await _drop(link);
    }
  }

  String get _deviceId => _cipher.identity.deviceId;

  String get deviceId => _deviceId;

  static String _key(String user, String device) => '$user|$device';

  bool _offers(String user, String device) => _key(userId, _deviceId).compareTo(_key(user, device)) < 0;

  @override
  Stream<RealtimeEvent> get events => _events.stream;

  @override
  Stream<RealtimeStatus> get statusChanges => _relay.statusChanges;

  @override
  bool get isConnected => _relay.isConnected;

  Stream<PeerFrame> get control => _control.stream;

  Stream<String> get peerReady => events.where((event) => event.type == readyType).map((event) => event.senderId);

  @override
  void setPresence(String value) => _relay.setPresence(value);

  List<String> openDevices(String user) => [
    for (final link in _links.values)
      if (link.userId == user && link.isOpen) link.deviceId,
  ];

  int bufferedAmount(String user, String device) => _links[_key(user, device)]?.channel?.bufferedAmount ?? 0;

  bool sendControl(String user, String device, String type, Map<String, dynamic> data) {
    final link = _links[_key(user, device)];
    final channel = link?.channel;
    if (channel == null || !channel.isOpen) return false;
    link!.lastActive = DateTime.now();
    channel.sendText(jsonEncode({'type': type, 'payload': data}));
    return true;
  }

  bool sendBinary(String user, String device, Uint8List bytes) {
    final link = _links[_key(user, device)];
    final channel = link?.channel;
    if (channel == null || !channel.isOpen) return false;
    link!.lastActive = DateTime.now();
    channel.sendBinary(bytes);
    return true;
  }

  @override
  bool send(String type, {String targetId = '', String targetDeviceId = '', Object? payload}) {
    if (targetId.isEmpty) return _relay.send(type, payload: payload);
    if (type == callRequestType) return _relay.send(type, targetId: targetId, payload: payload);
    if (!contentTypes.contains(type)) return false;
    final frame = jsonEncode({'type': type, 'payload': payload});
    if (frame.length > maxFrameLength) return false;
    if (targetDeviceId.isEmpty) {
      var sent = false;
      for (final link in _links.values.where((link) => link.userId == targetId && link.isOpen)) {
        link.lastActive = DateTime.now();
        link.channel!.sendText(frame);
        sent = true;
      }
      reach(targetId);
      return sent;
    }
    final link = _links[_key(targetId, targetDeviceId)];
    if (link != null && link.isOpen) {
      link.lastActive = DateTime.now();
      link.channel!.sendText(frame);
      return true;
    }
    unawaited(_ensure(targetId, targetDeviceId));
    if (type == 'message' && targetId != userId) _relay.send(hintType, targetId: targetId);
    return false;
  }

  @override
  void reach(String user) {
    if (_disposed) return;
    _wanted.add(user);
    unawaited(_reachAll(user));
  }

  Future<void> _reachAll(String user) async {
    if (!_relay.isConnected) return;
    try {
      final keys = await _keys.keysFor(user);
      for (final device in keys.devices) {
        if (user == userId && device.deviceId == _deviceId) continue;
        await _ensure(user, device.deviceId);
      }
    } on Exception {
      return;
    }
  }

  Future<void> _ensure(String user, String device) async {
    if (_disposed || !_relay.isConnected) return;
    final key = _key(user, device);
    final existing = _links[key];
    if (existing != null) {
      if (existing.isOpen || DateTime.now().difference(existing.startedAt) < connectTimeout) return;
      await _drop(existing);
    }
    if (_offers(user, device)) {
      await _offer(user, device);
      return;
    }
    if (_starting.contains(key)) return;
    final last = _hellos[key];
    if (last != null && DateTime.now().difference(last) < helloInterval) return;
    _hellos[key] = DateTime.now();
    await _signal(user, device, {'kind': 'hello'});
  }

  Future<void> _signal(String user, String device, Map<String, dynamic> body) async {
    final PublicDevice? target;
    try {
      target = await _keys.device(user, device);
    } on Exception {
      return;
    }
    if (target == null) return;
    final sealed = await _cipher.encrypt(user, target, {...body, 'at': DateTime.now().millisecondsSinceEpoch});
    _relay.send(signalType, targetId: user, targetDeviceId: device, payload: sealed);
  }

  Future<_Link?> _start(String user, String device, String sessionId) async {
    final key = _key(user, device);
    if (!_starting.add(key)) return null;
    final PeerSession session;
    try {
      session = await _connector.open(await _ice());
    } on Exception {
      return null;
    } finally {
      _starting.remove(key);
    }
    if (_disposed) {
      await session.close();
      return null;
    }
    final link = _Link(user, device, sessionId, session);
    _links[key] = link;
    unawaited(_await(link));
    return link;
  }

  Future<void> _offer(String user, String device) async {
    final sessionId = Kdf.randomBytes(8).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final link = await _start(user, device, sessionId);
    if (link == null) return;
    try {
      await _signal(user, device, {'kind': 'offer', 'sid': sessionId, 'sdp': await link.session.createOffer()});
    } on Exception {
      await _drop(link);
    }
  }

  Future<void> _await(_Link link) async {
    final PeerChannel channel;
    try {
      channel = await link.session.channel.timeout(connectTimeout);
    } on Object {
      await _drop(link);
      return;
    }
    if (_links[_key(link.userId, link.deviceId)] != link || _disposed) {
      await link.session.close();
      return;
    }
    link.channel = channel;
    link.subscription = channel.frames.listen((frame) => _onFrame(link, frame));
    unawaited(channel.closed.then((_) => _drop(link)));
    if (!_events.isClosed) _events.add(RealtimeEvent(type: readyType, senderId: link.userId, senderDeviceId: link.deviceId));
  }

  Future<void> _drop(_Link link) async {
    final key = _key(link.userId, link.deviceId);
    if (_links[key] == link) _links.remove(key);
    await link.subscription?.cancel();
    await link.session.close();
  }

  void _onFrame(_Link link, Object frame) {
    link.lastActive = DateTime.now();
    if (frame is Uint8List) {
      if (!_control.isClosed) _control.add(PeerFrame(userId: link.userId, deviceId: link.deviceId, binary: frame));
      return;
    }
    if (frame is! String || frame.length > maxFrameLength) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    if (type is! String) return;
    final payload = decoded['payload'];
    if (type.startsWith(controlPrefix)) {
      if (payload is Map && !_control.isClosed) {
        _control.add(PeerFrame(userId: link.userId, deviceId: link.deviceId, type: type, data: payload.cast<String, dynamic>()));
      }
      return;
    }
    if (!contentTypes.contains(type) || _events.isClosed) return;
    _events.add(RealtimeEvent(type: type, senderId: link.userId, senderDeviceId: link.deviceId, targetId: userId, targetDeviceId: _deviceId, payload: payload));
  }

  Future<void> _onRelayEvent(RealtimeEvent event) async {
    if (event.type != signalType) {
      if (!contentTypes.contains(event.type) && event.type != readyType && !_events.isClosed) _events.add(event);
      return;
    }
    final user = event.senderId;
    final device = event.senderDeviceId;
    if (user.isEmpty || device.isEmpty || (user == userId && device == _deviceId)) return;
    final PublicDevice? sender;
    try {
      sender = await _keys.device(user, device);
    } on Exception {
      return;
    }
    if (sender == null) return;
    final body = await _cipher.decrypt(user, sender, event.payload);
    final at = body?['at'];
    if (body == null || at is! int || DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)).abs() > signalMaxAge) return;
    final key = _key(user, device);
    switch (body['kind']) {
      case 'hello':
        if (!_offers(user, device)) return;
        final existing = _links[key];
        if (existing != null && existing.isOpen) return;
        if (existing != null) await _drop(existing);
        await _offer(user, device);
      case 'offer':
        final sdp = body['sdp'];
        final sessionId = body['sid'];
        if (_offers(user, device) || sdp is! String || sessionId is! String) return;
        final existing = _links[key];
        if (existing != null) await _drop(existing);
        final link = await _start(user, device, sessionId);
        if (link == null) return;
        try {
          await _signal(user, device, {'kind': 'answer', 'sid': sessionId, 'sdp': await link.session.acceptOffer(sdp)});
        } on Exception {
          await _drop(link);
        }
      case 'answer':
        final sdp = body['sdp'];
        final link = _links[key];
        if (link == null || link.isOpen || sdp is! String || body['sid'] != link.sessionId) return;
        try {
          await link.session.acceptAnswer(sdp);
        } on Exception {
          await _drop(link);
        }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _idleSweep?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    for (final link in _links.values.toList()) {
      await _drop(link);
    }
    await _events.close();
    await _control.close();
  }
}
