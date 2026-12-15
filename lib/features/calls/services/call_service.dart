import 'dart:async';

import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/peer_link.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../chat/services/key_directory.dart';
import '../../chat/services/message_cipher.dart';
import '../models/call.dart';
import 'call_media.dart';
import 'peer_volumes.dart';
import '../../../core/time/network_clock.dart';

class CallEnded {
  const CallEnded(this.call, this.reason);

  final Call call;
  final CallEndReason reason;
}

class CallService {
  CallService({
    required this.userId,
    required this._transport,
    required this._keys,
    required this._cipher,
    required this._media,
    required this._ice,
    required this._openDevices,
    this.silenced,
    this.onRecord,
    this.busy,
    this.audioDefaults,
    DateTime Function()? now,
    this.ringTimeout = const Duration(seconds: 45),
    this.linkWait = const Duration(seconds: 12),
    PeerVolumes? volumes,
  }) : _now = now ?? NetworkClock.now {
    this.volumes = volumes ?? PeerVolumes();
    _subscription = _transport.events.listen(_onEvent);
    _volumeChanges = this.volumes.changes.listen((user) {
      final link = _link;
      if (link != null && _call?.peerId == user) unawaited(_applyVolumes(link, user));
    });
  }

  static const requestType = 'call_request';
  static const maxAge = Duration(minutes: 2);
  static final _idPattern = RegExp(r'^[0-9a-f]{24}$');

  final String userId;
  final RealtimeTransport _transport;
  final KeyDirectory _keys;
  final MessageCipher _cipher;
  final CallMedia _media;
  final Future<IceConfig> Function() _ice;
  final List<String> Function(String userId) _openDevices;
  final DateTime Function() _now;
  final bool Function(String peerId)? silenced;
  final void Function(CallRecord record)? onRecord;
  final bool Function()? busy;
  final AudioDefaults Function()? audioDefaults;
  final Duration ringTimeout;
  late final PeerVolumes volumes;
  late final StreamSubscription<String> _volumeChanges;
  Duration linkWait;
  CallMediaException? lastMediaError;
  late final StreamSubscription<RealtimeEvent> _subscription;
  final _changes = StreamController<Call?>.broadcast();
  final _ended = StreamController<CallEnded>.broadcast();
  final _ready = StreamController<(String, String)>.broadcast();
  final Set<String> _seen = {};
  Call? _call;
  CallLink? _link;
  Timer? _ring;
  StreamSubscription<CallLinkState>? _linkStates;
  StreamSubscription<void>? _screenEnded;

  Call? get call => _call;
  CallLink? get link => _link;
  bool get canShareScreen => _media.canShareScreen;
  Stream<Call?> get changes => _changes.stream;
  Stream<CallEnded> get ended => _ended.stream;

  void _set(Call? call) {
    _call = call;
    if (!_changes.isClosed) _changes.add(call);
  }

  bool _current(String id) => _call?.id == id;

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

  Future<void> _sendToOpen(String user, String type, Map<String, dynamic> body) async {
    for (final device in _openDevices(user)) {
      if (user == userId && device == _cipher.identity.deviceId) continue;
      await _send(user, device, type, body);
    }
  }

  void _record(Call call, CallResult result) {
    final seconds = call.startedAt > 0 ? ((_now().millisecondsSinceEpoch - call.startedAt) / 1000).round() : 0;
    onRecord?.call(
      CallRecord(peerId: call.peerId, outgoing: call.outgoing, kind: call.kind, result: result, at: _now().millisecondsSinceEpoch, seconds: seconds),
    );
  }

  Future<void> _finish(CallEndReason reason, {CallResult? result}) async {
    final call = _call;
    if (call == null) return;
    _ring?.cancel();
    _ring = null;
    _set(null);
    final link = _link;
    _link = null;
    await _linkStates?.cancel();
    await _screenEnded?.cancel();
    _linkStates = null;
    _screenEnded = null;
    if (result != null) _record(call, result);
    if (!_ended.isClosed) _ended.add(CallEnded(call, reason));
    await link?.close();
  }

  Future<bool> start(String peerId, CallKind kind) async {
    if (_call != null || peerId == userId || (busy?.call() ?? false)) return false;
    final id = _newId();
    _set(Call(id: id, peerId: peerId, kind: kind, outgoing: true, phase: CallPhase.outgoing, cameraOff: kind == CallKind.voice));
    try {
      final devices = (await _keys.keysFor(peerId, refresh: true)).devices;
      final body = {'call': id, 'kind': kind.name, 'at': _now().millisecondsSinceEpoch};
      final envelope = {
        'call_type': kind == CallKind.video ? 'video' : 'voice',
        'devices': {for (final device in devices) device.deviceId: await _cipher.encrypt(peerId, device, body)},
      };
      if (!_current(id)) return false;
      _transport.send(requestType, targetId: peerId, payload: envelope);
      _transport.reach(peerId);
    } on Exception {
      if (_current(id)) await _finish(CallEndReason.unavailable);
      return false;
    }
    _ring = Timer(ringTimeout, () {
      if (_current(id) && _call!.phase == CallPhase.outgoing) {
        unawaited(_sendToOpen(peerId, 'call_end', {'call': id}));
        unawaited(_finish(CallEndReason.noAnswer, result: CallResult.canceled));
      }
    });
    return true;
  }

  Future<void> _attach(CallLink link, String id) async {
    _link = link;
    _linkStates = link.states.listen((state) {
      final call = _call;
      if (call == null || call.id != id) return;
      if (state == CallLinkState.connected && call.phase != CallPhase.active) {
        _set(call.copyWith(phase: CallPhase.active, startedAt: call.startedAt == 0 ? _now().millisecondsSinceEpoch : call.startedAt));
      } else if (state == CallLinkState.failed) {
        unawaited(hangUp(reason: CallEndReason.failed));
      }
    });
    _screenEnded = link.screenEnded.listen((_) => unawaited(setScreenSharing(false)));
    final peer = _call?.peerId;
    if (peer != null) await _applyVolumes(link, peer);
  }

  Future<void> _applyVolumes(CallLink link, String user) async {
    final volume = volumes.of(user);
    await link.setVolume(volume.voice);
    await link.setStreamVolume(volume.stream);
  }

  Future<CallLink?> _openLink(Call call) async {
    try {
      lastMediaError = null;
      final link = await _media.open(await _ice(), video: call.kind == CallKind.video);
      if (!_current(call.id)) {
        await link.close();
        return null;
      }
      await _attach(link, call.id);
      await _applyDefaults(link);
      return link;
    } on CallMediaException catch (e) {
      lastMediaError = e;
      return null;
    }
  }

  Future<void> _applyDefaults(CallLink link) async {
    final defaults = audioDefaults?.call();
    final call = _call;
    if (defaults == null || call == null || (!defaults.micOff && !defaults.deafened)) return;
    if (defaults.micOff) await link.setMicrophone(false);
    if (defaults.deafened) link.setDeafened(true);
    final current = _call;
    if (current != null && current.id == call.id) _set(current.copyWith(micOff: defaults.micOff, deafened: defaults.deafened));
  }

  Future<bool> accept() async {
    final call = _call;
    if (call == null || call.phase != CallPhase.incoming) return false;
    _ring?.cancel();
    _set(call.copyWith(phase: CallPhase.connecting, minimized: false));
    unawaited(_sendToOpen(userId, 'call_handled', {'call': call.id, 'answered': true}));
    final link = await _openLink(call);
    if (link == null) {
      if (_current(call.id)) {
        unawaited(_send(call.peerId, call.peerDevice, 'call_decline', {'call': call.id}));
        await _finish(CallEndReason.unavailable, result: CallResult.missed);
      }
      return false;
    }
    final offer = await link.offer();
    if (!_current(call.id)) return false;
    if (!await _send(call.peerId, call.peerDevice, 'call_accept', {'call': call.id, 'sdp': offer})) {
      if (_current(call.id)) await _finish(CallEndReason.failed, result: CallResult.missed);
      return false;
    }
    return true;
  }

  Future<void> decline() async {
    final call = _call;
    if (call == null || call.phase != CallPhase.incoming) return;
    unawaited(_sendToOpen(userId, 'call_handled', {'call': call.id, 'answered': false}));
    unawaited(_send(call.peerId, call.peerDevice, 'call_decline', {'call': call.id}));
    await _finish(CallEndReason.declined, result: CallResult.declined);
  }

  Future<void> hangUp({CallEndReason reason = CallEndReason.hangUp}) async {
    final call = _call;
    if (call == null) return;
    if (call.ringing) return decline();
    if (call.phase == CallPhase.outgoing) {
      unawaited(_sendToOpen(call.peerId, 'call_end', {'call': call.id}));
      return _finish(CallEndReason.canceled, result: CallResult.canceled);
    }
    unawaited(_send(call.peerId, call.peerDevice, 'call_end', {'call': call.id}));
    await _finish(reason, result: call.startedAt > 0 ? CallResult.answered : (call.outgoing ? CallResult.canceled : CallResult.missed));
  }

  void minimize(bool value) {
    final call = _call;
    if (call != null && call.ringing) _set(call.copyWith(minimized: value));
  }

  void _shareState() {
    final call = _call;
    if (call == null || call.peerDevice.isEmpty) return;
    unawaited(
      _send(call.peerId, call.peerDevice, 'call_state', {'call': call.id, 'mic': !call.micOff, 'camera': !call.cameraOff, 'screen': call.screenSharing}),
    );
  }

  Future<void> setMicrophone(bool enabled) async {
    final call = _call;
    if (call == null) return;
    await _link?.setMicrophone(enabled);
    _set(call.copyWith(micOff: !enabled));
    _shareState();
  }

  void setDeafened(bool deafened) {
    final call = _call;
    if (call == null) return;
    _link?.setDeafened(deafened);
    _set(call.copyWith(deafened: deafened));
  }

  Future<bool> setCamera(bool enabled) async {
    final link = _link;
    if (_call == null || link == null) return false;
    final done = await link.setCamera(enabled);
    final call = _call;
    if (call == null) return false;
    if (done) {
      _set(call.copyWith(cameraOff: !enabled));
      _shareState();
    }
    return done;
  }

  Future<bool> setScreenSharing(bool enabled) async {
    final link = _link;
    if (_call == null || link == null || (enabled && !_media.canShareScreen)) return false;
    final done = await link.setScreen(enabled);
    final call = _call;
    if (call == null) return false;
    if (done) {
      _set(call.copyWith(screenSharing: enabled));
      _shareState();
    }
    return done;
  }

  Future<void> _onEvent(RealtimeEvent event) async {
    switch (event.type) {
      case 'peer_ready':
        if (!_ready.isClosed) _ready.add((event.senderId, event.senderDeviceId));
      case requestType:
        await _onRequest(event);
      case 'call_accept' || 'call_answer' || 'call_decline' || 'call_busy' || 'call_end' || 'call_state' || 'call_handled':
        await _onSignal(event);
    }
  }

  Future<void> _onRequest(RealtimeEvent event) async {
    if (event.senderId == userId || event.senderId.isEmpty) return;
    final devices = event.data['devices'];
    if (devices is! Map) return;
    final body = await _open(event, devices[_cipher.identity.deviceId]);
    if (body == null || body.containsKey('group')) return;
    final id = body['call'];
    final kind = CallKind.fromWire(body['kind']);
    final at = body['at'];
    if (id is! String || !_idPattern.hasMatch(id) || kind == null || at is! int) return;
    final age = _now().millisecondsSinceEpoch - at;
    if (age < -maxAge.inMilliseconds || age > maxAge.inMilliseconds || !_seen.add(id)) return;
    if (_seen.length > 500) _seen.remove(_seen.first);
    final call = Call(
      id: id,
      peerId: event.senderId,
      peerDevice: event.senderDeviceId,
      kind: kind,
      outgoing: false,
      phase: CallPhase.incoming,
      cameraOff: kind == CallKind.voice,
    );
    if (_call != null || (busy?.call() ?? false)) {
      unawaited(_send(event.senderId, event.senderDeviceId, 'call_busy', {'call': id}));
      _record(call, CallResult.missed);
      return;
    }
    if (silenced?.call(event.senderId) ?? false) {
      _record(call, CallResult.missed);
      return;
    }
    _set(call);
    _transport.reach(event.senderId);
    _ring = Timer(ringTimeout, () {
      if (_current(id) && _call!.ringing) unawaited(_finish(CallEndReason.noAnswer, result: CallResult.missed));
    });
  }

  Future<void> _onSignal(RealtimeEvent event) async {
    final call = _call;
    if (call == null) return;
    final body = await _open(event, event.payload);
    if (body == null || body['call'] != call.id || !_current(call.id)) return;
    if (event.type == 'call_handled') {
      if (event.senderId == userId && call.ringing) await _finish(CallEndReason.answeredElsewhere);
      return;
    }
    if (event.senderId != call.peerId) return;
    final fromPeerDevice = call.peerDevice.isEmpty || call.peerDevice == event.senderDeviceId;
    switch (event.type) {
      case 'call_accept':
        final sdp = body['sdp'];
        if (!call.outgoing || call.phase != CallPhase.outgoing || sdp is! String) return;
        _ring?.cancel();
        final connecting = call.copyWith(phase: CallPhase.connecting, peerDevice: event.senderDeviceId);
        _set(connecting);
        final link = await _openLink(connecting);
        if (link == null) {
          if (_current(call.id)) await hangUp(reason: CallEndReason.unavailable);
          return;
        }
        final answer = await link.answer(sdp);
        if (!_current(call.id)) return;
        await _send(call.peerId, event.senderDeviceId, 'call_answer', {'call': call.id, 'sdp': answer});
        _shareState();
      case 'call_answer':
        final sdp = body['sdp'];
        if (call.outgoing || call.phase != CallPhase.connecting || !fromPeerDevice || sdp is! String) return;
        await _link?.complete(sdp);
        _shareState();
      case 'call_decline':
        if (call.outgoing && call.phase == CallPhase.outgoing) await _finish(CallEndReason.declined, result: CallResult.declined);
      case 'call_busy':
        if (call.outgoing && call.phase == CallPhase.outgoing) await _finish(CallEndReason.busy, result: CallResult.canceled);
      case 'call_end':
        if (call.ringing) {
          await _finish(CallEndReason.canceled, result: CallResult.missed);
        } else if (fromPeerDevice) {
          await _finish(
            CallEndReason.remoteHangUp,
            result: call.startedAt > 0 ? CallResult.answered : (call.outgoing ? CallResult.canceled : CallResult.missed),
          );
        }
      case 'call_state':
        if (!fromPeerDevice) return;
        _set(call.copyWith(remoteMicOff: body['mic'] == false, remoteCameraOff: body['camera'] != true, remoteScreenSharing: body['screen'] == true));
    }
  }

  Future<void> dispose() async {
    await hangUp();
    await _subscription.cancel();
    await _volumeChanges.cancel();
    await _changes.close();
    await _ended.close();
    await _ready.close();
  }
}
