import 'dart:async';

import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/peer_link.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../chat/services/key_directory.dart';
import '../../chat/services/message_cipher.dart';
import '../models/call.dart';
import '../models/group_call.dart';
import 'call_media.dart';
import 'call_service.dart';
import 'peer_volumes.dart';
import '../../../core/time/network_clock.dart';

class GroupCallService {
  GroupCallService({
    required this.userId,
    required this._transport,
    required this._keys,
    required this._cipher,
    required this._media,
    required this._ice,
    required this._openDevices,
    required this._members,
    this.busy,
    this.silenced,
    this.onRecord,
    this.audioDefaults,
    DateTime Function()? now,
    this.ringTimeout = const Duration(seconds: 45),
    this.linkWait = const Duration(seconds: 12),
    this.aliveEvery = const Duration(seconds: 60),
    PeerVolumes? volumes,
  }) : _now = now ?? NetworkClock.now,
       volumes = volumes ?? PeerVolumes() {
    _subscription = _transport.events.listen(_onEvent);
    _volumeChanges = this.volumes.changes.listen((user) {
      for (final entry in _peers.entries) {
        if (entry.key.startsWith('$user|')) unawaited(_applyVolumes(entry.value, user));
      }
    });
  }

  final PeerVolumes volumes;
  late final StreamSubscription<String> _volumeChanges;

  Future<void> _applyVolumes(PeerMedia peer, String user) async {
    final volume = volumes.of(user);
    await peer.setVolume(volume.voice);
    await peer.setStreamVolume(volume.stream);
  }

  static const roomTimeout = Duration(seconds: 150);
  static final _idPattern = RegExp(r'^[0-9a-f]{24}$');
  static const types = {'gcall_join', 'gcall_offer', 'gcall_answer', 'gcall_leave', 'gcall_state', 'gcall_alive'};

  final String userId;
  final RealtimeTransport _transport;
  final KeyDirectory _keys;
  final MessageCipher _cipher;
  final CallMedia _media;
  final Future<IceConfig> Function() _ice;
  final List<String> Function(String userId) _openDevices;
  final List<String> Function(String groupId) _members;
  final bool Function()? busy;
  final bool Function(String groupId)? silenced;
  final void Function(CallRecord record)? onRecord;
  final AudioDefaults Function()? audioDefaults;
  final DateTime Function() _now;
  final Duration ringTimeout;
  final Duration linkWait;
  final Duration aliveEvery;
  late final StreamSubscription<RealtimeEvent> _subscription;
  final _changes = StreamController<GroupCall?>.broadcast();
  final _roomChanges = StreamController<Map<String, ActiveRoom>>.broadcast();
  final _ready = StreamController<(String, String)>.broadcast();
  final Map<String, PeerMedia> _peers = {};
  final Map<String, StreamSubscription<CallLinkState>> _peerStates = {};
  final Map<String, ActiveRoom> _rooms = {};
  final Set<String> _seen = {};
  GroupCall? _call;
  LocalMedia? _local;
  Timer? _ring;
  Timer? _alive;
  StreamSubscription<void>? _screenEnded;

  GroupCall? get call => _call;
  LocalMedia? get local => _local;
  PeerMedia? peer(String key) => _peers[key];
  CallMediaException? lastMediaError;

  bool get canShareScreen => _media.canShareScreen;
  Stream<GroupCall?> get changes => _changes.stream;
  Stream<Map<String, ActiveRoom>> get roomChanges => _roomChanges.stream;

  Map<String, ActiveRoom> get rooms {
    final cutoff = _now().millisecondsSinceEpoch - roomTimeout.inMilliseconds;
    _rooms.removeWhere((_, room) => room.seenAt < cutoff);
    return Map.unmodifiable(_rooms);
  }

  String get _me => '$userId|${_cipher.identity.deviceId}';

  void _set(GroupCall? call) {
    _call = call;
    if (!_changes.isClosed) _changes.add(call);
  }

  void _room(String groupId, String callId, CallKind kind, {int people = 0}) {
    _rooms[groupId] = ActiveRoom(callId: callId, kind: kind, seenAt: _now().millisecondsSinceEpoch, people: people);
    if (!_roomChanges.isClosed) _roomChanges.add(rooms);
  }

  void _dropRoom(String groupId, String callId) {
    if (_rooms[groupId]?.callId != callId) return;
    _rooms.remove(groupId);
    if (!_roomChanges.isClosed) _roomChanges.add(rooms);
  }

  static String _newId() => Kdf.randomBytes(12).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  Future<Map<String, dynamic>?> _open(RealtimeEvent event, Object? sealed) async {
    try {
      final sender = await _keys.device(event.senderId, event.senderDeviceId);
      if (sender == null) return null;
      return await _cipher.decrypt(event.senderId, sender, sealed);
    } on Exception {
      return null;
    }
  }

  Future<bool> _send(String user, String device, String type, Map<String, dynamic> body) async {
    final PublicDevice? target;
    try {
      target = await _keys.device(user, device);
    } on Exception {
      return false;
    }
    if (target == null) return false;
    final payload = await _cipher.encrypt(user, target, body);
    if (_transport.send(type, targetId: user, targetDeviceId: device, payload: payload)) return true;
    _transport.reach(user);
    try {
      await _ready.stream.firstWhere((ready) => ready == (user, device)).timeout(linkWait);
    } on TimeoutException {
      return false;
    } on StateError {
      return false;
    }
    return _transport.send(type, targetId: user, targetDeviceId: device, payload: payload);
  }

  Future<void> _sendToAll(String user, String type, Map<String, dynamic> body) async {
    try {
      for (final device in (await _keys.keysFor(user)).devices) {
        if (user == userId && device.deviceId == _cipher.identity.deviceId) continue;
        unawaited(_send(user, device.deviceId, type, body));
      }
    } on Exception {
      return;
    }
  }

  void _record(GroupCall call, CallResult result) {
    final seconds = call.startedAt > 0 ? ((_now().millisecondsSinceEpoch - call.startedAt) / 1000).round() : 0;
    onRecord?.call(
      CallRecord(peerId: call.groupId, outgoing: call.inviter == userId, kind: call.kind, result: result, at: _now().millisecondsSinceEpoch, seconds: seconds),
    );
  }

  Future<bool> _prepare(GroupCall call) async {
    lastMediaError = null;
    try {
      final local = await _media.local(video: call.kind == CallKind.video);
      if (_call?.id != call.id) {
        await local.close();
        return false;
      }
      _local = local;
      _screenEnded = local.screenEnded.listen((_) => unawaited(setScreenSharing(false)));
      final defaults = audioDefaults?.call();
      if (defaults != null && (defaults.micOff || defaults.deafened)) {
        if (defaults.micOff) await local.setMicrophone(false);
        if (defaults.deafened) local.setDeafened(true);
        final current = _call;
        if (current != null && current.id == call.id) _set(current.copyWith(micOff: defaults.micOff, deafened: defaults.deafened));
      }
      return true;
    } on CallMediaException catch (error) {
      lastMediaError = error;
      return false;
    }
  }

  void _startAlive(GroupCall call) {
    _alive?.cancel();
    _alive = Timer.periodic(aliveEvery, (_) {
      final current = _call;
      if (current == null || !current.joined) return;
      _room(current.groupId, current.id, current.kind, people: current.connectedCount + 1);
      final inCall = {for (final participant in current.participants.values) participant.userId};
      for (final member in _members(current.groupId)) {
        if (inCall.contains(member)) continue;
        for (final device in _openDevices(member)) {
          unawaited(
            _send(member, device, 'gcall_alive', {
              'call': current.id,
              'group': current.groupId,
              'kind': current.kind.name,
              'people': current.connectedCount + 1,
            }),
          );
        }
      }
    });
  }

  Future<bool> start(String groupId, CallKind kind) async {
    final members = _members(groupId);
    if (_call != null || (busy?.call() ?? false) || members.isEmpty) return false;
    final call = GroupCall(id: _newId(), groupId: groupId, kind: kind, inviter: userId, joined: true, cameraOff: kind == CallKind.voice);
    _set(call);
    if (!await _prepare(call)) {
      if (_call?.id == call.id) _set(null);
      return false;
    }
    _room(groupId, call.id, kind, people: 1);
    _startAlive(call);
    final body = {'call': call.id, 'kind': kind.name, 'at': _now().millisecondsSinceEpoch, 'group': groupId};
    for (final member in members) {
      try {
        final devices = (await _keys.keysFor(member, refresh: true)).devices;
        final envelope = {
          'call_type': kind == CallKind.video ? 'video' : 'voice',
          'devices': {for (final device in devices) device.deviceId: await _cipher.encrypt(member, device, body)},
        };
        _transport.send(CallService.requestType, targetId: member, payload: envelope);
        _transport.reach(member);
      } on Exception {
        continue;
      }
    }
    return true;
  }

  Future<bool> join({String? groupId}) async {
    var call = _call;
    if (call == null && groupId != null) {
      final room = rooms[groupId];
      if (room == null || (busy?.call() ?? false)) return false;
      call = GroupCall(id: room.callId, groupId: groupId, kind: room.kind, inviter: '', cameraOff: room.kind == CallKind.voice);
      _set(call);
    }
    if (call == null || call.joined) return false;
    _ring?.cancel();
    final joined = call.copyWith(joined: true);
    _set(joined);
    if (!await _prepare(joined)) {
      if (_call?.id == joined.id) await _finish(CallResult.missed);
      return false;
    }
    _room(joined.groupId, joined.id, joined.kind);
    _startAlive(joined);
    for (final member in _members(joined.groupId)) {
      unawaited(_sendToAll(member, 'gcall_join', {'call': joined.id, 'group': joined.groupId, 'kind': joined.kind.name}));
    }
    unawaited(_sendToAll(userId, 'gcall_join', {'call': joined.id, 'group': joined.groupId, 'kind': joined.kind.name}));
    return true;
  }

  Future<void> decline() async {
    final call = _call;
    if (call == null || call.joined) return;
    await _finish(CallResult.declined);
  }

  Future<void> leave() async {
    final call = _call;
    if (call == null) return;
    if (!call.joined) return decline();
    for (final participant in call.participants.values) {
      unawaited(_send(participant.userId, participant.deviceId, 'gcall_leave', {'call': call.id}));
    }
    if (call.participants.isEmpty) _dropRoom(call.groupId, call.id);
    await _finish(call.startedAt > 0 ? CallResult.answered : CallResult.canceled);
  }

  Future<void> _finish(CallResult result) async {
    final call = _call;
    if (call == null) return;
    _ring?.cancel();
    _alive?.cancel();
    _ring = null;
    _alive = null;
    _set(null);
    for (final key in _peers.keys.toList()) {
      await _closePeer(key);
    }
    await _screenEnded?.cancel();
    _screenEnded = null;
    final local = _local;
    _local = null;
    await local?.close();
    _record(call, result);
  }

  Future<void> _closePeer(String key) async {
    await _peerStates.remove(key)?.cancel();
    await _peers.remove(key)?.close();
  }

  void _updateParticipant(String key, GroupParticipant Function(GroupParticipant current) change) {
    final call = _call;
    final current = call?.participants[key];
    if (call == null || current == null) return;
    final next = change(current);
    final participants = {...call.participants, key: next};
    _set(call.copyWith(participants: participants, startedAt: call.startedAt == 0 && next.connected ? _now().millisecondsSinceEpoch : call.startedAt));
  }

  Future<PeerMedia?> _peerFor(GroupCall call, String user, String device) async {
    final key = '$user|$device';
    final local = _local;
    if (local == null) return null;
    if (call.participants.length >= GroupCall.maxParticipants - 1 && !call.participants.containsKey(key)) return null;
    await _closePeer(key);
    final PeerMedia peer;
    try {
      peer = await local.connect(await _ice());
    } on Exception {
      return null;
    }
    if (_call?.id != call.id) {
      await peer.close();
      return null;
    }
    _peers[key] = peer;
    unawaited(_applyVolumes(peer, user));
    _peerStates[key] = peer.states.listen((state) {
      if (state == CallLinkState.connected) {
        _updateParticipant(key, (participant) => participant.copyWith(connected: true));
        _shareState(only: key);
      } else {
        unawaited(_removeParticipant(key));
      }
    });
    final latest = _call!;
    _set(
      latest.copyWith(
        participants: {
          ...latest.participants,
          key: GroupParticipant(userId: user, deviceId: device),
        },
      ),
    );
    return peer;
  }

  Future<void> _removeParticipant(String key) async {
    await _closePeer(key);
    final call = _call;
    if (call == null || !call.participants.containsKey(key)) return;
    _set(call.copyWith(participants: {...call.participants}..remove(key)));
  }

  void _shareState({String? only}) {
    final call = _call;
    if (call == null || !call.joined) return;
    final body = {'call': call.id, 'mic': !call.micOff, 'camera': !call.cameraOff, 'screen': call.screenSharing};
    for (final participant in call.participants.values) {
      if (only != null && participant.key != only) continue;
      unawaited(_send(participant.userId, participant.deviceId, 'gcall_state', body));
    }
  }

  Future<void> setMicrophone(bool enabled) async {
    final call = _call;
    if (call == null || _local == null) return;
    await _local!.setMicrophone(enabled);
    _set(_call!.copyWith(micOff: !enabled));
    _shareState();
  }

  void setDeafened(bool deafened) {
    final call = _call;
    if (call == null) return;
    _local?.setDeafened(deafened);
    _set(call.copyWith(deafened: deafened));
  }

  Future<bool> setCamera(bool enabled) async {
    final local = _local;
    if (_call == null || local == null) return false;
    final done = await local.setCamera(enabled);
    if (done && _call != null) {
      _set(_call!.copyWith(cameraOff: !enabled));
      _shareState();
    }
    return done;
  }

  Future<bool> setScreenSharing(bool enabled) async {
    final local = _local;
    if (_call == null || local == null || (enabled && !_media.canShareScreen)) return false;
    final done = await local.setScreen(enabled);
    if (done && _call != null) {
      _set(_call!.copyWith(screenSharing: enabled));
      _shareState();
    }
    return done;
  }

  Future<void> _onEvent(RealtimeEvent event) async {
    if (event.type == 'peer_ready') {
      if (!_ready.isClosed) _ready.add((event.senderId, event.senderDeviceId));
      return;
    }
    if (event.type == CallService.requestType) return _onRequest(event);
    if (!types.contains(event.type)) return;
    if (event.senderId == userId && event.senderDeviceId == _cipher.identity.deviceId) return;
    final body = await _open(event, event.payload);
    final id = body?['call'];
    if (body == null || id is! String || !_idPattern.hasMatch(id)) return;
    final key = '${event.senderId}|${event.senderDeviceId}';
    final call = _call;
    switch (event.type) {
      case 'gcall_join' || 'gcall_alive':
        final group = body['group'];
        final kind = CallKind.fromWire(body['kind']);
        if (group is! String || kind == null || !_allowed(group, event.senderId)) return;
        final people = body['people'];
        _room(group, id, kind, people: people is int && people > 0 && people <= GroupCall.maxParticipants ? people : 0);
        if (event.type == 'gcall_alive' || event.senderId == userId) return;
        if (call == null || call.id != id || call.groupId != group || !call.joined) return;
        if (_me.compareTo(key) < 0) {
          final peer = await _peerFor(call, event.senderId, event.senderDeviceId);
          if (peer == null) return;
          final offer = await peer.offer();
          if (_call?.id != id) return;
          await _send(event.senderId, event.senderDeviceId, 'gcall_offer', {'call': id, 'sdp': offer});
        } else if (!call.participants.containsKey(key)) {
          await _send(event.senderId, event.senderDeviceId, 'gcall_join', {'call': id, 'group': group, 'kind': call.kind.name});
        }
      case 'gcall_offer':
        final sdp = body['sdp'];
        if (call == null || call.id != id || !call.joined || sdp is! String || !_allowed(call.groupId, event.senderId)) return;
        if (_me.compareTo(key) < 0) return;
        final peer = await _peerFor(call, event.senderId, event.senderDeviceId);
        if (peer == null) return;
        final answer = await peer.answer(sdp);
        if (_call?.id != id) return;
        await _send(event.senderId, event.senderDeviceId, 'gcall_answer', {'call': id, 'sdp': answer});
      case 'gcall_answer':
        final sdp = body['sdp'];
        if (call == null || call.id != id || sdp is! String) return;
        await _peers[key]?.complete(sdp);
      case 'gcall_leave':
        if (call == null || call.id != id) return;
        await _removeParticipant(key);
      case 'gcall_state':
        if (call == null || call.id != id) return;
        _updateParticipant(
          key,
          (participant) => participant.copyWith(micOff: body['mic'] == false, cameraOff: body['camera'] != true, screenSharing: body['screen'] == true),
        );
    }
  }

  bool _allowed(String groupId, String user) => user == userId || _members(groupId).contains(user);

  Future<void> _onRequest(RealtimeEvent event) async {
    if (event.senderId == userId || event.senderId.isEmpty) return;
    final devices = event.data['devices'];
    if (devices is! Map) return;
    final body = await _open(event, devices[_cipher.identity.deviceId]);
    final group = body?['group'];
    if (body == null || group is! String) return;
    final id = body['call'];
    final kind = CallKind.fromWire(body['kind']);
    final at = body['at'];
    if (id is! String || !_idPattern.hasMatch(id) || kind == null || at is! int || !_allowed(group, event.senderId)) return;
    final age = _now().millisecondsSinceEpoch - at;
    if (age < -CallService.maxAge.inMilliseconds || age > CallService.maxAge.inMilliseconds || !_seen.add(id)) return;
    if (_seen.length > 500) _seen.remove(_seen.first);
    _room(group, id, kind, people: 1);
    final call = GroupCall(id: id, groupId: group, kind: kind, inviter: event.senderId, cameraOff: kind == CallKind.voice);
    if (_call != null || (busy?.call() ?? false) || (silenced?.call(group) ?? false)) {
      _record(call, CallResult.missed);
      return;
    }
    _set(call);
    _ring = Timer(ringTimeout, () {
      if (_call?.id == id && !_call!.joined) unawaited(_finish(CallResult.missed));
    });
  }

  Future<void> dispose() async {
    await leave();
    await _subscription.cancel();
    await _volumeChanges.cancel();
    await _changes.close();
    await _roomChanges.close();
    await _ready.close();
  }
}
