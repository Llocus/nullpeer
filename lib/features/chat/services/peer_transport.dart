import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/peer_link.dart';
import '../../../core/realtime/realtime_client.dart';
import 'key_directory.dart';
import 'message_cipher.dart';
import '../../../core/time/network_clock.dart';
import '../../../core/realtime/candidate_filter.dart';

class PeerFrame {
  const PeerFrame({required this.userId, required this.deviceId, this.type = '', this.data = const {}, this.binary});

  final String userId;
  final String deviceId;
  final String type;
  final Map<String, dynamic> data;
  final Uint8List? binary;
}

enum LinkRoute { direct, relayed, connecting, server, failing, idle }

class LinkReport {
  const LinkReport({required this.userId, required this.deviceId, required this.route, this.rtt, this.failures = 0, this.retryAt});

  final String userId;
  final String deviceId;
  final LinkRoute route;
  final Duration? rtt;
  final int failures;
  final DateTime? retryAt;
}

class _Link {
  _Link(this.userId, this.deviceId, this.sessionId, this.session);

  final String userId;
  final String deviceId;
  final String sessionId;
  final PeerSession session;
  final DateTime startedAt = DateTime.now();
  DateTime lastActive = DateTime.now();
  DateTime openedAt = DateTime.now();
  DateTime? awaitingSince;
  DateTime? probedAt;
  int lastBuffered = 0;
  final _pings = <DateTime>[];
  final _delays = <Duration>[];
  PeerChannel? channel;
  StreamSubscription<Object>? subscription;
  StreamSubscription<void>? stalls;
  StreamSubscription<void>? recoveries;
  StreamSubscription<String>? candidates;
  final List<String> outgoing = [];
  Timer? flush;
  Timer? restartTimer;
  Timer? routeTimer;
  bool relayed = false;
  bool described = false;
  bool restarting = false;
  DateTime? restartedAt;
  DateTime? stalledAt;
  DateTime keptAt = DateTime.now();
  bool answered = false;
  CandidateFilter filter = CandidateFilter();
  bool responsive = false;
  bool fellBack = false;

  static const _delaysKept = 5;

  bool get isOpen => channel?.isOpen ?? false;

  bool get measuring => _pings.isNotEmpty;

  Duration? get rtt {
    if (_delays.isEmpty) return null;
    final sorted = [..._delays]..sort();
    return sorted[(sorted.length - 1) ~/ 2];
  }

  void ping(String frame) {
    _pings.add(DateTime.now());
    channel?.sendText(frame);
  }

  void ponged() {
    if (_pings.isEmpty) return;
    _delays.add(DateTime.now().difference(_pings.removeAt(0)));
    if (_delays.length > _delaysKept) _delays.removeAt(0);
  }
}

class PeerTransport implements RealtimeTransport {
  PeerTransport({
    required this.userId,
    required this._relay,
    required this._keys,
    required this._cipher,
    required this._connector,
    required this._ice,
    this.replyTimeout = const Duration(seconds: 6),
    this.probeTimeout = const Duration(seconds: 4),
    this.watchEvery = const Duration(milliseconds: 500),
    this.connectTimeout = const Duration(seconds: 30),
    this.responsiveConnectTimeout = const Duration(seconds: 12),
    this.fallbackAfter = const Duration(seconds: 4),
    this.quietBase = const Duration(seconds: 20),
    this.quietMax = const Duration(minutes: 10),
    this.quietMaxIdle = const Duration(hours: 1),
    this.trickle = true,
    this.restartAfter = const Duration(seconds: 2),
    this.cachedLinks = 3,
    this.backgroundCache = const Duration(minutes: 3),
    this.foregroundIdle = const Duration(minutes: 15),
    this.keepAlive = const Duration(seconds: 25),
    this.routeChecks = const [Duration(seconds: 6), Duration(seconds: 15), Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2)],
    this.routeEvery = const Duration(minutes: 5),
    this.refreshRelay,
  }) {
    _subscriptions
      ..add(_relay.events.listen(_onRelayEvent))
      ..add(
        _relay.statusChanges.listen((status) {
          if (status != RealtimeStatus.connected || _background) return;
          networkChanged();
        }),
      );
  }

  static const signalType = 'p2p_signal';
  static const relayFrameType = 'p2p_frame';
  static const fallbackType = 'peer_fallback';
  static const fallbackFor = Duration(minutes: 10);
  static const relayedPerSecond = 20;
  static const relayableTypes = {
    'message',
    'message_copy',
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
    'once_viewed',
    'message_ack',
    'message_read',
    'message_read_ack',
    'op_ack',
    'ratchet_reset',
    'profile',
    'read_sync',
  };
  static const hintType = 'message_hint';
  static const readyType = 'peer_ready';
  static const callRequestType = 'call_request';
  static const controlPrefix = 'blob_';
  static const helloInterval = Duration(seconds: 8);
  static const signalMaxAge = Duration(minutes: 2);
  static const idleAfter = Duration(seconds: 20);
  static const idleSweep = Duration(seconds: 10);
  static const maxFrameLength = 256 << 10;
  static const pingType = 'link_ping';
  static const pongType = 'link_pong';
  static const helloGrace = Duration(seconds: 5);
  static const candidateBatch = Duration(milliseconds: 150);
  static const maxCandidates = 32;
  static const maxGathered = 256;
  static const pendingCandidatesFor = Duration(seconds: 30);
  static const restartEvery = Duration(seconds: 4);
  static const silentLimit = Duration(seconds: 45);
  static const recentlyAlive = Duration(minutes: 2);
  static const minDrain = 16 << 10;
  static const replyTypes = {'message', 'message_copy'};
  static const contentTypes = {
    'message',
    'call_sfx',
    'call_sfx_part',
    'call_sfx_want',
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
    'message_read_ack',
    'op_ack',
    'ratchet_reset',
    'read_sync',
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
    'wa_digest',
    'wa_want',
    'wa_items',
    'theme_state',
    'theme_photo_want',
    'theme_photo_part',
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
  final Duration replyTimeout;
  final Duration probeTimeout;
  final Duration watchEvery;
  final Duration connectTimeout;
  final Duration responsiveConnectTimeout;
  final Duration fallbackAfter;
  final Duration quietBase;
  final Duration quietMax;
  final Duration quietMaxIdle;
  final bool trickle;
  final Duration restartAfter;
  final int cachedLinks;
  final Duration backgroundCache;
  final Duration foregroundIdle;
  final Duration keepAlive;
  final List<Duration> routeChecks;
  final Duration routeEvery;
  final void Function()? refreshRelay;
  DateTime? _refreshedAt;
  final Set<String> _trickles = {};
  final Map<String, Future<void>> _signalChains = {};
  final Map<String, DateTime> _awaitingReply = {};
  final Map<String, DateTime> _aliveAt = {};
  final Map<String, (DateTime, List<String>)> _pendingCandidates = {};
  final Map<String, (int, DateTime)> _quiet = {};
  final Map<String, DateTime> _unreachable = {};
  final Map<String, Timer> _givingUp = {};
  var _relayedSecond = 0;
  var _relayedCount = 0;
  Timer? _watchdog;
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
    if (value) return;
    final latest = DateTime.now().add(quietMax);
    _quiet.updateAll((_, entry) => entry.$2.isAfter(latest) ? (entry.$1, latest) : entry);
    for (final link in _links.values.toList()) {
      if (!link.isOpen) continue;
      _probe(link);
      if (link.relayed) _watchRoute(link, 0);
    }
    for (final user in _wanted.toList()) {
      reach(user);
    }
  }

  static const replyFloor = Duration(seconds: 2);
  static const probeFloor = Duration(seconds: 1);

  Duration _wait(_Link link, Duration fixed, Duration floor) {
    final rtt = link.rtt;
    if (rtt == null || (link.channel?.bufferedAmount ?? 0) > 0) return fixed;
    final low = floor < fixed ? floor : fixed;
    final wait = rtt * 4;
    return wait < low ? low : (wait > fixed ? fixed : wait);
  }

  void networkChanged() {
    if (_disposed || _background || !_relay.isConnected) return;
    for (final link in _links.values.toList()) {
      if (!link.isOpen) continue;
      if (_canRestart(link)) {
        link.awaitingSince ??= DateTime.now();
        link.probedAt = DateTime.now();
        _watch();
        unawaited(_restart(link));
        continue;
      }
      _probe(link, fresh: true);
    }
    for (final user in _wanted.toList()) {
      reach(user);
    }
  }

  void _expectReply(_Link link) {
    link.awaitingSince ??= DateTime.now();
    _watch();
  }

  void _probe(_Link link, {bool fresh = false}) {
    final channel = link.channel;
    if (channel == null || !channel.isOpen) return;
    if (fresh && link.probedAt != null) return;
    link.awaitingSince ??= DateTime.now();
    link.probedAt = DateTime.now();
    link.ping(_pingFrame);
    _watch();
  }

  static final _pingFrame = jsonEncode({'type': pingType});

  void measureDelays() {
    if (_disposed) return;
    for (final link in _links.values) {
      if (link.isOpen && !link.channel!.stalled && !link.measuring) link.ping(_pingFrame);
    }
  }

  void _watch() {
    if (_watchdog != null || _disposed) return;
    _watchdog = Timer.periodic(watchEvery, (_) => _checkLinks());
  }

  void _checkLinks() {
    final now = DateTime.now();
    var waiting = false;
    for (final link in _links.values.toList()) {
      final since = link.awaitingSince;
      if (since == null || !link.isOpen) continue;
      waiting = true;
      if (!link.fellBack && _struggling(link)) {
        link.fellBack = true;
        if (!_events.isClosed) _events.add(RealtimeEvent(type: fallbackType, senderId: link.userId, senderDeviceId: link.deviceId));
      }
      if (now.difference(since) >= silentLimit) {
        unawaited(_replace(link));
        continue;
      }
      if (link.channel!.stalled) {
        final stalledFor = now.difference(link.stalledAt ?? since);
        final restarted = link.restartedAt;
        if (!_capable(link)) {
          if (stalledFor >= restartAfter + probeTimeout) unawaited(_replace(link));
        } else if (link.answered && restarted != null && now.difference(restarted) >= probeTimeout) {
          unawaited(_replace(link));
        } else if (stalledFor >= restartAfter && _restartDue(link, now)) {
          unawaited(_restart(link));
        }
        continue;
      }
      final buffered = link.channel!.bufferedAmount;
      final draining = buffered > 0 && link.lastBuffered - buffered >= (minDrain * watchEvery.inMilliseconds / 2000).ceil();
      link.lastBuffered = buffered;
      if (draining) {
        link.awaitingSince = now;
        link.probedAt = null;
        continue;
      }
      final probed = link.probedAt;
      if (probed == null) {
        if (now.difference(since) >= _wait(link, replyTimeout, replyFloor)) _probe(link);
        continue;
      }
      if (now.difference(probed) < _wait(link, probeTimeout, probeFloor)) continue;
      if (_capable(link)) {
        if (!link.answered) {
          if (_restartDue(link, now)) unawaited(_restart(link));
          continue;
        }
        if (now.difference(probed) < _settle(link)) continue;
      }
      unawaited(_replace(link));
    }
    if (_awaitingReply.isNotEmpty) {
      _checkSignaling(now);
      waiting = waiting || _awaitingReply.isNotEmpty;
    }
    if (!waiting) {
      _watchdog?.cancel();
      _watchdog = null;
    }
  }

  Future<void> _replace(_Link link) async {
    await _drop(link);
    _hellos.remove(_key(link.userId, link.deviceId));
    _wanted.add(link.userId);
    await _ensure(link.userId, link.deviceId);
  }

  int get openLinks => _links.values.where((link) => link.isOpen).length;

  Future<void> closeIdle({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final open = _links.values.where((link) => link.isOpen && link.channel!.bufferedAmount == 0).toList()..sort((a, b) => b.lastActive.compareTo(a.lastActive));
    for (var index = 0; index < open.length; index++) {
      final link = open[index];
      final limit = !_background ? foregroundIdle : (index < cachedLinks ? backgroundCache : idleAfter);
      if (at.difference(link.lastActive) >= limit) await _drop(link);
    }
    _pendingCandidates.removeWhere((_, entry) => at.difference(entry.$1) > pendingCandidatesFor);
    if (!_background) keepLinksAlive(now: at);
    if (_links.isEmpty && _pendingCandidates.isEmpty) {
      _idleSweep?.cancel();
      _idleSweep = null;
    }
  }

  void _sweep() {
    if (_idleSweep != null || _disposed) return;
    _idleSweep = Timer.periodic(idleSweep, (_) => unawaited(closeIdle()));
  }

  void keepLinksAlive({DateTime? now}) {
    final at = now ?? DateTime.now();
    for (final link in _links.values.toList()) {
      if (!link.isOpen || link.awaitingSince != null || link.channel!.stalled) continue;
      final last = link.lastActive.isAfter(link.keptAt) ? link.lastActive : link.keptAt;
      if (at.difference(last) < keepAlive) continue;
      link.keptAt = at;
      _probe(link);
    }
  }

  Duration _settle(_Link link) {
    final floor = probeTimeout * 5 ~/ 8;
    final scaled = (link.rtt ?? Duration.zero) * 6;
    const cap = Duration(seconds: 15);
    if (scaled <= floor) return floor;
    return scaled > cap ? cap : scaled;
  }

  bool _restartDue(_Link link, DateTime now) => link.restartedAt == null || now.difference(link.restartedAt!) >= restartEvery;

  bool _capable(_Link link) => trickle && _trickles.contains(_key(link.userId, link.deviceId));

  bool _canRestart(_Link link) => trickle && _relay.isConnected && _trickles.contains(_key(link.userId, link.deviceId));

  void _checkSignaling(DateTime now) {
    final refresh = refreshRelay;
    _awaitingReply.removeWhere((key, _) {
      final alive = _aliveAt[key];
      return refresh == null || alive == null || now.difference(alive) > recentlyAlive;
    });
    if (refresh == null) return;
    final last = _refreshedAt;
    if (last != null && now.difference(last) < restartEvery) return;
    for (final entry in _awaitingReply.entries) {
      if (now.difference(entry.value) < restartEvery) continue;
      _refreshedAt = now;
      _awaitingReply.clear();
      refresh();
      return;
    }
  }

  Future<void> _restart(_Link link) async {
    if (!_capable(link) || link.restarting || _links[_key(link.userId, link.deviceId)] != link) return;
    if (!_relay.isConnected) return;
    link.restartedAt = DateTime.now();
    if (!_offers(link.userId, link.deviceId)) {
      await _signal(link.userId, link.deviceId, {'kind': 'restart_please', 'sid': link.sessionId});
      return;
    }
    link.restarting = true;
    link.described = false;
    link.filter = CandidateFilter();
    try {
      final sdp = await link.session.restart();
      await _signal(link.userId, link.deviceId, {'kind': 'restart', 'sid': link.sessionId, 'sdp': sdp});
      link.described = true;
      _sendCandidates(link);
    } on Exception {
      link.described = true;
    } finally {
      link.restarting = false;
    }
  }

  static String _candidateText(String candidate) {
    try {
      final decoded = jsonDecode(candidate);
      final text = decoded is Map ? decoded['c'] : null;
      return text is String ? text : candidate;
    } on FormatException {
      return candidate;
    }
  }

  void _queueCandidate(_Link link, String candidate) {
    if (!trickle || !_trickles.contains(_key(link.userId, link.deviceId)) || link.outgoing.length >= maxGathered) return;
    link.outgoing.add(candidate);
    _sendCandidates(link);
  }

  void _sendCandidates(_Link link) {
    if (!link.described || link.outgoing.isEmpty || link.flush != null) return;
    link.flush = Timer(candidateBatch, () {
      link.flush = null;
      if (_links[_key(link.userId, link.deviceId)] != link || link.outgoing.isEmpty) return;
      final batch = link.filter.select(link.outgoing, text: _candidateText).take(maxCandidates).toList();
      link.outgoing.clear();
      if (batch.isEmpty) return;
      unawaited(_signal(link.userId, link.deviceId, {'kind': 'candidates', 'sid': link.sessionId, 'list': batch}));
    });
  }

  Future<void> _addCandidates(_Link link, List<String> candidates) async {
    for (final candidate in candidates) {
      try {
        await link.session.addCandidate(candidate);
      } on Exception {
        return;
      }
    }
  }

  void _adoptPending(_Link link) {
    final pending = _pendingCandidates.remove(link.sessionId);
    if (pending != null) unawaited(_addCandidates(link, pending.$2));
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

  bool linkOpen(String user, String device) => _links[_key(user, device)]?.isOpen ?? false;

  bool canDeliver(String user, String device) => linkOpen(user, device) || _fallbackReady(user, device);

  bool get relayConnected => _relay.isConnected;

  List<LinkReport> diagnostics() {
    final keys = {..._links.keys, ..._quiet.keys, ..._unreachable.keys};
    final reports = <LinkReport>[];
    for (final key in keys) {
      final split = key.indexOf('|');
      if (split <= 0) continue;
      final user = key.substring(0, split);
      final device = key.substring(split + 1);
      final link = _links[key];
      final quiet = _quiet[key];
      final route = switch (link) {
        final open? when open.isOpen => open.relayed ? LinkRoute.relayed : LinkRoute.direct,
        _ when _fallbackReady(user, device) => LinkRoute.server,
        _? => LinkRoute.connecting,
        null when quiet != null => LinkRoute.failing,
        null => LinkRoute.idle,
      };
      reports.add(
        LinkReport(
          userId: user,
          deviceId: device,
          route: route,
          rtt: link != null && link.isOpen ? link.rtt : null,
          failures: quiet?.$1 ?? 0,
          retryAt: quiet?.$2,
        ),
      );
    }
    reports.sort((a, b) => '${a.userId}|${a.deviceId}'.compareTo('${b.userId}|${b.deviceId}'));
    return reports;
  }

  bool _fallbackReady(String user, String device) {
    if (!_relay.isConnected || (user == userId && device == _deviceId)) return false;
    final key = _key(user, device);
    final now = DateTime.now();
    final failed = _unreachable[key];
    return failed != null && now.difference(failed) < fallbackFor;
  }

  void _answering(_Link link) {
    link.responsive = true;
    final key = _key(link.userId, link.deviceId);
    _givingUp.putIfAbsent(
      key,
      () => Timer(fallbackAfter, () {
        _givingUp.remove(key);
        if (!_disposed && !linkOpen(link.userId, link.deviceId)) _unreachableNow(key, link.userId, link.deviceId);
      }),
    );
  }

  bool _struggling(_Link link) {
    final since = link.awaitingSince;
    if (!_relay.isConnected || since == null) return false;
    return (link.channel!.stalled || link.channel!.bufferedAmount == 0) && DateTime.now().difference(since) >= fallbackAfter;
  }

  void _unreachableNow(String key, String user, String device) {
    _unreachable[key] = DateTime.now();
    if (!_events.isClosed) _events.add(RealtimeEvent(type: fallbackType, senderId: user, senderDeviceId: device));
  }

  bool _relayAllowed() {
    final second = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (second != _relayedSecond) {
      _relayedSecond = second;
      _relayedCount = 0;
    }
    return ++_relayedCount <= relayedPerSecond;
  }

  Future<void> _sendRelayed(String user, String device, String frame) async {
    final PublicDevice? target;
    try {
      target = await _keys.device(user, device);
    } on Exception {
      return;
    }
    if (target == null || _disposed) return;
    final sealed = await _cipher.encrypt(user, target, {'frame': frame});
    _relay.send(relayFrameType, targetId: user, targetDeviceId: device, payload: sealed);
  }

  Future<void> _onRelayedFrame(String user, String device, RealtimeEvent event) async {
    final PublicDevice? sender;
    try {
      sender = await _keys.device(user, device);
    } on Exception {
      return;
    }
    if (sender == null) return;
    final body = await _cipher.decrypt(user, sender, event.payload);
    final frame = body?['frame'];
    if (frame is String && !linkOpen(user, device)) _unreachable[_key(user, device)] = DateTime.now();
    if (frame is! String || frame.length > maxFrameLength) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    if (type is! String || !relayableTypes.contains(type) || _events.isClosed) return;
    _events.add(RealtimeEvent(type: type, senderId: user, senderDeviceId: device, targetId: userId, targetDeviceId: _deviceId, payload: decoded['payload']));
  }

  void wake(String user, String device, String type, {bool retry = false}) {
    if (_disposed) return;
    _wanted.add(user);
    if (!retry) _quiet.remove(_key(user, device));
    unawaited(_ensure(user, device));
    if (type == 'message' && user != userId && !retry) _relay.send(hintType, targetId: user);
  }

  int bufferedAmount(String user, String device) => _links[_key(user, device)]?.channel?.bufferedAmount ?? 0;

  Future<int> queued(String user, String device) async => await _links[_key(user, device)]?.channel?.queued() ?? 0;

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
        if (replyTypes.contains(type)) _expectReply(link);
        sent = true;
      }
      reach(targetId, retry: true);
      return sent;
    }
    final link = _links[_key(targetId, targetDeviceId)];
    if (link != null && link.isOpen) {
      if (relayableTypes.contains(type) && _struggling(link) && _relayAllowed()) unawaited(_sendRelayed(targetId, targetDeviceId, frame));
      link.lastActive = DateTime.now();
      link.channel!.sendText(frame);
      if (replyTypes.contains(type)) _expectReply(link);
      return true;
    }
    unawaited(_ensure(targetId, targetDeviceId));
    if (relayableTypes.contains(type) && _fallbackReady(targetId, targetDeviceId) && _relayAllowed()) {
      unawaited(_sendRelayed(targetId, targetDeviceId, frame));
      return true;
    }
    if (type == 'message' && targetId != userId) _relay.send(hintType, targetId: targetId);
    return false;
  }

  @override
  void reach(String user, {bool retry = false}) {
    if (_disposed) return;
    _wanted.add(user);
    if (!retry) _quiet.removeWhere((key, _) => key.startsWith('$user|'));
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
    if (_disposed) return;
    if (!_relay.isConnected) {
      if (!_background) refreshRelay?.call();
      return;
    }
    final key = _key(user, device);
    final existing = _links[key];
    if (existing != null) {
      final age = DateTime.now().difference(existing.startedAt);
      if (existing.isOpen || age < (existing.responsive ? responsiveConnectTimeout : connectTimeout)) return;
      if (!existing.responsive) _failed(key);
      await _drop(existing);
    }
    final quiet = _quiet[key];
    if (quiet != null && DateTime.now().isBefore(quiet.$2)) return;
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
    final sealed = await _cipher.encrypt(user, target, {...body, 'at': NetworkClock.now().millisecondsSinceEpoch, if (trickle) 'tr': 1});
    _relay.send(signalType, targetId: user, targetDeviceId: device, payload: sealed);
    if (const {'hello', 'offer', 'restart', 'restart_please'}.contains(body['kind'])) {
      _awaitingReply.putIfAbsent(_key(user, device), DateTime.now);
      _watch();
    }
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
    _sweep();
    link.candidates = session.candidates.listen((candidate) => _queueCandidate(link, candidate));
    unawaited(_await(link));
    return link;
  }

  Future<void> _offer(String user, String device) async {
    final sessionId = Kdf.randomBytes(8).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final link = await _start(user, device, sessionId);
    if (link == null) return;
    final fast = trickle && _trickles.contains(_key(user, device));
    try {
      await _signal(user, device, {'kind': 'offer', 'sid': sessionId, 'sdp': await link.session.createOffer(trickle: fast), if (fast) 'trickle': true});
      link.described = true;
      _sendCandidates(link);
    } on Exception {
      await _drop(link);
    }
  }

  Future<void> _await(_Link link) async {
    final PeerChannel channel;
    try {
      channel = await link.session.channel.timeout(connectTimeout);
    } on Object {
      final key = _key(link.userId, link.deviceId);
      if (_links[key] == link && !link.responsive) _failed(key);
      if (_links[key] == link && link.responsive) _unreachableNow(key, link.userId, link.deviceId);
      await _drop(link);
      return;
    }
    _quiet.remove(_key(link.userId, link.deviceId));
    _unreachable.remove(_key(link.userId, link.deviceId));
    _givingUp.remove(_key(link.userId, link.deviceId))?.cancel();
    if (_links[_key(link.userId, link.deviceId)] != link || _disposed) {
      await link.session.close();
      return;
    }
    link.channel = channel;
    link.openedAt = DateTime.now();
    link.subscription = channel.frames.listen((frame) => _onFrame(link, frame));
    link.stalls = channel.stalls.listen((_) => _stalled(link));
    link.recoveries = channel.recoveries.listen((_) => _recovered(link));
    _probe(link);
    _watchRoute(link, 0);
    unawaited(channel.closed.then((_) => _drop(link)));
    if (!_events.isClosed) _events.add(RealtimeEvent(type: readyType, senderId: link.userId, senderDeviceId: link.deviceId));
  }

  static const routeSettle = Duration(seconds: 3);

  void _watchRoute(_Link link, int attempt) {
    link.routeTimer?.cancel();
    link.routeTimer = Timer(attempt < routeChecks.length ? routeChecks[attempt] : routeEvery, () => unawaited(_checkRoute(link, attempt)));
  }

  Future<void> _checkRoute(_Link link, int attempt) async {
    final relayed = await link.channel?.relayed();
    if (_disposed || !link.isOpen || _links[_key(link.userId, link.deviceId)] != link) return;
    link.relayed = relayed ?? link.relayed;
    if (link.relayed && !_background && _canRestart(link)) {
      if (!_offers(link.userId, link.deviceId)) await Future<void>.delayed(routeSettle);
      if (_disposed || !link.isOpen) return;
      final restarted = link.restartedAt;
      if (restarted == null || DateTime.now().difference(restarted) >= routeSettle * 2) await _restart(link);
    }
    if (!_disposed && link.isOpen) _watchRoute(link, attempt + 1);
  }

  void _stalled(_Link link) {
    link.stalledAt = DateTime.now();
    link.awaitingSince ??= DateTime.now();
    _watch();
    link.restartTimer?.cancel();
    link.restartTimer = Timer(restartAfter, () {
      link.restartTimer = null;
      if ((link.channel?.stalled ?? false) && _restartDue(link, DateTime.now())) unawaited(_restart(link));
    });
  }

  void _recovered(_Link link) {
    link.restartTimer?.cancel();
    link.restartTimer = null;
    link.stalledAt = null;
    link.probedAt = null;
    link.awaitingSince = null;
    _probe(link);
    if (!_events.isClosed) _events.add(RealtimeEvent(type: readyType, senderId: link.userId, senderDeviceId: link.deviceId));
  }

  Future<void> _drop(_Link link) async {
    final key = _key(link.userId, link.deviceId);
    if (_links[key] == link) _links.remove(key);
    link.flush?.cancel();
    link.restartTimer?.cancel();
    link.routeTimer?.cancel();
    await link.subscription?.cancel();
    await link.stalls?.cancel();
    await link.recoveries?.cancel();
    await link.candidates?.cancel();
    await link.session.close();
  }

  void _onFrame(_Link link, Object frame) {
    link.awaitingSince = null;
    link.probedAt = null;
    link.answered = false;
    link.fellBack = false;
    link.keptAt = DateTime.now();
    _aliveAt[_key(link.userId, link.deviceId)] = DateTime.now();
    if (frame is Uint8List) {
      link.lastActive = DateTime.now();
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
    if (type == pingType) {
      link.channel?.sendText(jsonEncode({'type': pongType}));
      return;
    }
    if (type == pongType) {
      link.ponged();
      return;
    }
    link.lastActive = DateTime.now();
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

  void _failed(String key) {
    final fails = (_quiet[key]?.$1 ?? 0) + 1;
    final wait = quietBase * (1 << (fails - 1).clamp(0, 10));
    final cap = _background ? quietMaxIdle : quietMax;
    _quiet[key] = (fails, DateTime.now().add(wait > cap ? cap : wait));
  }

  void _wake(RealtimeEvent event) {
    switch (event.type) {
      case 'device_online':
        final key = _key(event.senderId, event.senderDeviceId);
        _quiet.remove(key);
        _hellos.remove(key);
      case 'presence':
        final user = event.data['user_id'];
        final status = event.data['status'];
        if (user is String && status is String && status != 'offline') {
          _quiet.removeWhere((key, _) => key.startsWith('$user|'));
          _hellos.removeWhere((key, _) => key.startsWith('$user|'));
        }
    }
  }

  Future<void> _onRelayEvent(RealtimeEvent event) async {
    if (event.type != signalType && event.type != relayFrameType) {
      _wake(event);
      if (!contentTypes.contains(event.type) && event.type != readyType && event.type != fallbackType && !_events.isClosed) _events.add(event);
      return;
    }
    final user = event.senderId;
    final device = event.senderDeviceId;
    if (user.isEmpty || device.isEmpty || (user == userId && device == _deviceId)) return;
    final key = _key(user, device);
    final previous = _signalChains[key];
    final current = () async {
      if (previous != null) await previous;
      try {
        if (event.type == relayFrameType) {
          await _onRelayedFrame(user, device, event);
        } else {
          await _onSignal(user, device, event);
        }
      } on Object {
        return;
      }
    }();
    _signalChains[key] = current;
    await current;
    if (_signalChains[key] == current) _signalChains.remove(key);
  }

  void _gone(String user, String device, Object? sessionId) {
    if (sessionId is String) unawaited(_signal(user, device, {'kind': 'gone', 'sid': sessionId}));
  }

  Future<void> _onSignal(String user, String device, RealtimeEvent event) async {
    if (_disposed) return;
    final PublicDevice? sender;
    try {
      sender = await _keys.device(user, device);
    } on Exception {
      return;
    }
    if (sender == null) return;
    final body = await _cipher.decrypt(user, sender, event.payload);
    final at = body?['at'];
    if (body == null || at is! int || NetworkClock.now().difference(DateTime.fromMillisecondsSinceEpoch(at)).abs() > signalMaxAge) return;
    final key = _key(user, device);
    _quiet.remove(key);
    if (trickle && body['tr'] == 1) _trickles.add(key);
    _awaitingReply.remove(key);
    switch (body['kind']) {
      case 'hello':
        if (!_offers(user, device)) return;
        final existing = _links[key];
        if (existing != null && existing.isOpen && DateTime.now().difference(existing.openedAt) < helloGrace) return;
        if (existing != null && !existing.isOpen) {
          final sentAfter = at > NetworkClock.ofLocal(existing.startedAt).millisecondsSinceEpoch;
          if (!sentAfter && DateTime.now().difference(existing.startedAt) < helloInterval) return;
        }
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
        _answering(link);
        _adoptPending(link);
        try {
          final fast = trickle && (body['trickle'] == true || body['tr'] == 1);
          await _signal(user, device, {'kind': 'answer', 'sid': sessionId, 'sdp': await link.session.acceptOffer(sdp, trickle: fast)});
          link.described = true;
          _sendCandidates(link);
        } on Exception {
          await _drop(link);
        }
      case 'answer':
        final sdp = body['sdp'];
        final link = _links[key];
        if (link == null || link.isOpen || sdp is! String || body['sid'] != link.sessionId) return;
        _answering(link);
        try {
          await link.session.acceptAnswer(sdp);
        } on Exception {
          await _drop(link);
        }
      case 'candidates':
        final sessionId = body['sid'];
        final list = body['list'];
        if (!trickle || sessionId is! String || list is! List) return;
        final candidates = list.whereType<String>().where((candidate) => candidate.length <= 1024).take(maxCandidates).toList();
        final link = _links[key];
        if (link != null && link.sessionId == sessionId) {
          await _addCandidates(link, candidates);
          return;
        }
        if (_pendingCandidates.length >= 64) return;
        final pending = _pendingCandidates[sessionId];
        _pendingCandidates[sessionId] = (pending?.$1 ?? DateTime.now(), [...?pending?.$2, ...candidates].take(maxCandidates).toList());
        _sweep();
      case 'restart':
        final sdp = body['sdp'];
        final link = _links[key];
        if (!trickle || _offers(user, device) || sdp is! String) return;
        if (link == null || body['sid'] != link.sessionId) {
          _gone(user, device, body['sid']);
          return;
        }
        link.answered = true;
        link.described = false;
        link.filter = CandidateFilter();
        link.restartedAt = DateTime.now();
        try {
          await _signal(user, device, {'kind': 'restarted', 'sid': link.sessionId, 'sdp': await link.session.acceptOffer(sdp, trickle: true)});
        } on Exception {
          await _drop(link);
          return;
        } finally {
          link.described = true;
        }
        _sendCandidates(link);
        _probe(link);
      case 'restarted':
        final sdp = body['sdp'];
        final link = _links[key];
        if (!trickle || !_offers(user, device) || sdp is! String || link == null || body['sid'] != link.sessionId) return;
        try {
          await link.session.acceptAnswer(sdp);
        } on Exception {
          await _drop(link);
          return;
        }
        link.answered = true;
        _probe(link);
      case 'restart_please':
        final link = _links[key];
        if (!trickle || !_offers(user, device)) return;
        if (link == null || body['sid'] != link.sessionId) {
          _gone(user, device, body['sid']);
          return;
        }
        if (link.restartedAt != null && DateTime.now().difference(link.restartedAt!) < restartAfter) return;
        await _restart(link);
      case 'gone':
        final link = _links[key];
        if (!trickle || link == null || body['sid'] != link.sessionId) return;
        await _replace(link);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _idleSweep?.cancel();
    _watchdog?.cancel();
    _watchdog = null;
    for (final timer in _givingUp.values) {
      timer.cancel();
    }
    _givingUp.clear();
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
