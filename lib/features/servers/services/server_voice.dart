import 'dart:async';

import '../../../core/realtime/peer_link.dart';
import '../../calls/models/call.dart';
import '../../calls/services/call_media.dart';
import '../../calls/services/peer_volumes.dart';
import '../protocol/certificate.dart';
import '../protocol/server_state.dart';
import 'server_node.dart';

class VoiceSession {
  const VoiceSession({
    required this.serverId,
    required this.channelId,
    this.micOff = false,
    this.deafened = false,
    this.camera = false,
    this.screen = false,
    this.connected = const {},
    this.speaking = const {},
  });

  final String serverId;
  final String channelId;
  final bool micOff;
  final bool deafened;
  final bool camera;
  final bool screen;
  final Set<String> connected;
  final Set<String> speaking;

  VoiceSession copyWith({bool? micOff, bool? deafened, bool? camera, bool? screen, Set<String>? connected, Set<String>? speaking}) => VoiceSession(
    serverId: serverId,
    channelId: channelId,
    micOff: micOff ?? this.micOff,
    deafened: deafened ?? this.deafened,
    camera: camera ?? this.camera,
    screen: screen ?? this.screen,
    connected: connected ?? this.connected,
    speaking: speaking ?? this.speaking,
  );
}

enum VoiceJoinError { busy, full, noAccess, media, missing }

class ServerVoice {
  ServerVoice({
    required this.media,
    required this.ice,
    required this.nodeOf,
    this.busy,
    this.retryAfter = const Duration(seconds: 8),
    this.onSound,
    this.levelEvery = const Duration(milliseconds: 250),
    this.connectWithin = const Duration(seconds: 30),
    PeerVolumes? volumes,
  }) : volumes = volumes ?? PeerVolumes() {
    _volumeChanges = this.volumes.changes.listen((user) {
      for (final entry in _peers.entries) {
        if (entry.key.startsWith('$user|')) unawaited(_applyVolumes(entry.key, entry.value));
      }
    });
  }

  final PeerVolumes volumes;
  final Duration connectWithin;
  final Map<String, Timer> _dials = {};
  late final StreamSubscription<String> _volumeChanges;

  final CallMedia media;
  final Future<IceConfig> Function() ice;
  final ServerNode? Function(String serverId) nodeOf;
  final bool Function()? busy;
  final Duration retryAfter;
  final void Function(String sound)? onSound;
  final Duration levelEvery;

  static const speakingLevel = 0.02;
  static const speakingHold = Duration(milliseconds: 450);
  AudioDefaults Function()? audioDefaults;

  static const maxParticipants = 8;

  VoiceSession? _session;
  LocalMedia? _local;
  final Map<String, PeerMedia> _peers = {};
  final Map<String, StreamSubscription<CallLinkState>> _peerStates = {};
  final Map<String, DateTime> _attempts = {};
  Set<String> _knownPeers = {};
  Set<String> _knownScreen = {};
  StreamSubscription<void>? _nodeChanges;
  StreamSubscription<(String, Map<String, dynamic>)>? _signals;
  StreamSubscription<void>? _screenEnded;
  Timer? _levels;
  bool _measuring = false;
  final Map<String, DateTime> _loud = {};
  final _changes = StreamController<VoiceSession?>.broadcast();

  VoiceSession? get session => _session;
  bool get active => _session != null;
  LocalMedia? get local => _local;
  bool get canShareScreen => media.canShareScreen;
  PeerMedia? peer(String key) => _peers[key];
  double volume(String key) => volumes.voice(_userOf(key));
  double streamVolume(String key) => volumes.stream(_userOf(key));

  static String _userOf(String key) => key.split('|').first;

  Future<void> _applyVolumes(String key, PeerMedia peer) async {
    final volume = volumes.of(_userOf(key));
    await peer.setVolume(volume.voice);
    await peer.setStreamVolume(volume.stream);
  }

  Stream<VoiceSession?> get changes => _changes.stream;

  Future<void> setVolume(String key, double value) async => volumes.setVoice(_userOf(key), value);

  Future<void> setStreamVolume(String key, double value) async => volumes.setStream(_userOf(key), value);

  void _set(VoiceSession? session) {
    _session = session;
    if (!_changes.isClosed) _changes.add(session);
  }

  String _me(ServerNode node) => '${node.myId}|${node.link.deviceId}';

  Future<VoiceJoinError?> join(String serverId, String channelId) async {
    final node = nodeOf(serverId);
    final channel = node?.state?.channel(channelId);
    if (node == null || channel == null || channel.kind != ChannelKind.voice) return VoiceJoinError.missing;
    if (!node.canRead(channelId)) return VoiceJoinError.noAccess;
    final current = _session;
    if (current != null && current.serverId == serverId && current.channelId == channelId) return null;
    if (current == null && (busy?.call() ?? false)) return VoiceJoinError.busy;
    final others = node.voiceIn(channelId).where((presence) => presence.key != _me(node)).length;
    if (others >= maxParticipants - 1) return VoiceJoinError.full;
    await leave();
    final session = VoiceSession(serverId: serverId, channelId: channelId);
    _set(session);
    onSound?.call('sounds/voice_joined.mp3');
    try {
      final local = await media.local(video: false);
      if (_session != session) {
        await local.close();
        return VoiceJoinError.busy;
      }
      _local = local;
      _screenEnded = local.screenEnded.listen((_) => unawaited(setScreen(false)));
    } on CallMediaException {
      if (_session == session) _set(null);
      return VoiceJoinError.media;
    }
    final defaults = audioDefaults?.call();
    final local = _local;
    if (local != null && defaults != null && (defaults.micOff || defaults.deafened)) {
      if (defaults.micOff) await local.setMicrophone(false);
      if (defaults.deafened) local.setDeafened(true);
      if (_session != session) return VoiceJoinError.busy;
      _set(session.copyWith(micOff: defaults.micOff, deafened: defaults.deafened));
    }
    _levels = Timer.periodic(levelEvery, (_) => unawaited(_measure()));
    _nodeChanges = node.changes.listen((_) => unawaited(_sync()));
    _signals = node.voiceSignals.listen((signal) => unawaited(_onSignal(signal.$1, signal.$2)));
    await _announce();
    await _sync();
    return null;
  }

  Future<void> _announce() async {
    final session = _session;
    if (session == null) return;
    await nodeOf(session.serverId)
        ?.announceVoice(channel: session.channelId, micOff: session.micOff, deafened: session.deafened, camera: session.camera, screen: session.screen);
  }

  Future<void> leave() async {
    final session = _session;
    if (session == null) return;
    onSound?.call('sounds/voice_left.mp3');
    _knownPeers.clear();
    _knownScreen.clear();
    _set(null);
    _levels?.cancel();
    _levels = null;
    _loud.clear();
    await _nodeChanges?.cancel();
    await _signals?.cancel();
    await _screenEnded?.cancel();
    _nodeChanges = null;
    _signals = null;
    _screenEnded = null;
    for (final key in _peers.keys.toList()) {
      await _close(key);
    }
    _attempts.clear();
    final local = _local;
    _local = null;
    await local?.close();
    await nodeOf(session.serverId)?.announceVoice(channel: '');
  }

  Future<void> _measure() async {
    final session = _session;
    final node = session == null ? null : nodeOf(session.serverId);
    if (session == null || node == null || _measuring) return;
    _measuring = true;
    try {
      final now = DateTime.now();
      var mine = 0.0;
      for (final entry in _peers.entries.toList()) {
        final levels = await entry.value.audioLevels();
        if (levels.incoming >= speakingLevel) _loud[entry.key] = now;
        if (levels.outgoing > mine) mine = levels.outgoing;
      }
      final current = _session;
      if (current == null || current.serverId != session.serverId || current.channelId != session.channelId) return;
      final me = _me(node);
      if (mine >= speakingLevel && !current.micOff) _loud[me] = now;
      _loud.removeWhere((key, at) => now.difference(at) > speakingHold || (key != me && !_peers.containsKey(key)));
      final speaking = _loud.keys.toSet();
      if (speaking.length != current.speaking.length || !speaking.containsAll(current.speaking)) _set(current.copyWith(speaking: speaking));
    } finally {
      _measuring = false;
    }
  }

  Future<void> _close(String key) async {
    _dials.remove(key)?.cancel();
    await _peerStates.remove(key)?.cancel();
    await _peers.remove(key)?.close();
    final session = _session;
    if (session != null && session.connected.contains(key)) _set(session.copyWith(connected: {...session.connected}..remove(key)));
  }

  PeerMedia _track(String key, PeerMedia peer) {
    _peers[key] = peer;
    _dials.remove(key)?.cancel();
    _dials[key] = Timer(connectWithin, () {
      if (_peers[key] == peer && !(_session?.connected.contains(key) ?? false)) unawaited(_close(key).then((_) => _sync()));
    });
    unawaited(_applyVolumes(key, peer));
    _peerStates[key] = peer.states.listen((state) {
      final session = _session;
      if (session == null) return;
      if (state == CallLinkState.connected) {
        _dials.remove(key)?.cancel();
        _set(session.copyWith(connected: {...session.connected, key}));
      } else {
        unawaited(_close(key));
      }
    });
    return peer;
  }

  Future<void> _sync() async {
    final session = _session;
    final local = _local;
    final node = session == null ? null : nodeOf(session.serverId);
    if (session == null || local == null || node == null) return;
    if (node.state?.channel(session.channelId) == null || !node.canRead(session.channelId)) {
      await leave();
      return;
    }
    final me = _me(node);
    final present = {for (final presence in node.voiceIn(session.channelId)) presence.key: presence}..remove(me);
    for (final key in _peers.keys.where((key) => !present.containsKey(key)).toList()) {
      await _close(key);
    }
    final previous = _knownPeers;
    _knownPeers = present.keys.toSet();
    if (previous.isNotEmpty) {
      final joined = present.keys.where((k) => !previous.contains(k));
      final left = previous.where((k) => !present.containsKey(k));
      if (joined.isNotEmpty) onSound?.call('sounds/voice_joined.mp3');
      if (left.isNotEmpty) onSound?.call('sounds/voice_left.mp3');
    }
    final previousScreen = _knownScreen;
    final currentScreen = {
      for (final p in present.values)
        if (p.screen) p.key,
    };
    _knownScreen = currentScreen;
    if (currentScreen.difference(previousScreen).isNotEmpty) {
      onSound?.call('sounds/voice_screen_on.mp3');
    }
    final now = DateTime.now();
    for (final presence in present.values) {
      if (_peers.containsKey(presence.key) || me.compareTo(presence.key) >= 0) continue;
      final last = _attempts[presence.key];
      if (last != null && now.difference(last) < retryAfter) continue;
      _attempts[presence.key] = now;
      unawaited(_offer(node, session, presence));
    }
  }

  Future<void> _offer(ServerNode node, VoiceSession session, VoicePresence presence) async {
    final local = _local;
    if (local == null) return;
    final PeerMedia peer;
    try {
      peer = await local.connect(await ice());
    } on Exception {
      return;
    }
    if (_session?.channelId != session.channelId || _peers.containsKey(presence.key)) {
      await peer.close();
      return;
    }
    _track(presence.key, peer);
    final String sdp;
    try {
      sdp = await peer.offer();
    } on Object {
      if (_peers[presence.key] == peer) await _close(presence.key);
      return;
    }
    final sent = await node.sendVoiceSignal(presence.userId, presence.deviceId, {'k': 'offer', 'c': session.channelId, 'sdp': sdp});
    if (!sent) await _close(presence.key);
  }

  Future<void> _onSignal(String sender, Map<String, dynamic> body) async {
    final session = _session;
    final from = body['from'];
    if (session == null || from is! String) return;
    final node = nodeOf(session.serverId);
    if (node == null) return;
    if (body['k'] == 'voice_mod') {
      final target = body['target'];
      final action = body['action'];
      final channel = body['channel'];
      if (target != null && target != node.myId) return;
      final senderRole = node.roleOf(sender);
      final myRole = node.roleOf(node.myId);
      final isOwner = senderRole == ServerRole.owner;
      final hasMovePerm = node.permissionsOf(sender) & Permission.moveVoice != 0;
      final outranksMe = senderRole.index > myRole.index;
      if (!isOwner && (!hasMovePerm || !outranksMe)) return;
      if (action == 'disconnect') {
        await leave();
      } else if (action == 'move' && channel is String && channel.isNotEmpty) {
        await join(session.serverId, channel);
      }
      return;
    }
    final local = _local;
    final sdp = body['sdp'];
    if (local == null || sdp is! String || body['c'] != session.channelId) return;
    final key = '$sender|$from';
    switch (body['k']) {
      case 'offer':
        if (_me(node).compareTo(key) <= 0) return;
        await _close(key);
        final PeerMedia peer;
        try {
          peer = await local.connect(await ice());
        } on Exception {
          return;
        }
        if (_session?.channelId != session.channelId) {
          await peer.close();
          return;
        }
        _track(key, peer);
        final String answer;
        try {
          answer = await peer.answer(sdp);
        } on Object {
          if (_peers[key] == peer) await _close(key);
          return;
        }
        await node.sendVoiceSignal(sender, from, {'k': 'answer', 'c': session.channelId, 'sdp': answer});
      case 'answer':
        await _peers[key]?.complete(sdp);
    }
  }

  Future<void> setMicrophone(bool enabled) async {
    final session = _session;
    if (session == null) return;
    await _local?.setMicrophone(enabled);
    _set(session.copyWith(micOff: !enabled));
    await _announce();
  }

  Future<void> setDeafened(bool deafened) async {
    final session = _session;
    if (session == null) return;
    _local?.setDeafened(deafened);
    _set(session.copyWith(deafened: deafened));
    await _announce();
  }

  Future<bool> setCamera(bool enabled) async {
    final session = _session;
    final local = _local;
    if (session == null || local == null || !await local.setCamera(enabled)) return false;
    _set(_session!.copyWith(camera: enabled));
    await _announce();
    return true;
  }

  Future<bool> setScreen(bool enabled) async {
    final session = _session;
    final local = _local;
    if (session == null || local == null || (enabled && !media.canShareScreen) || !await local.setScreen(enabled)) return false;
    _set(_session!.copyWith(screen: enabled));
    await _announce();
    return true;
  }

  Future<void> dispose() async {
    await leave();
    await _volumeChanges.cancel();
    await _changes.close();
  }
}
