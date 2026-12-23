import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'peer_link.dart';
import 'candidate_filter.dart';
import 'peer_connection_release.dart';
import 'relayed_route.dart';

class WebRtcConnector implements PeerConnector {
  const WebRtcConnector();

  @override
  Future<PeerSession> open(IceConfig ice) async {
    final connection = await createPeerConnection({
      'iceServers': [
        if (ice.urls.isNotEmpty) {'urls': ice.urls, 'username': ?ice.username, 'credential': ?ice.credential},
      ],
      'sdpSemantics': 'unified-plan',
      'continualGatheringPolicy': 'gather_continually',
    });
    return _WebRtcSession(connection);
  }
}

class _WebRtcSession implements PeerSession {
  _WebRtcSession(this._connection) {
    _connection.onDataChannel = _adopt;
    _connection.onIceCandidate = (candidate) {
      final text = candidate.candidate;
      if (text == null || text.isEmpty || _candidates.isClosed) return;
      if (!text.contains(' typ host')) _settle?.call();
      _candidates.add(jsonEncode({'c': text, 'm': candidate.sdpMid, 'i': candidate.sdpMLineIndex}));
    };
    _connection.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed || state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _stalled?.cancel();
        _stalled = null;
        _fail(StateError('peer connection $state'));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        if (_stalled != null) return;
        _open?._stall();
        _stalled = Timer(stallGrace, () => _fail(StateError('peer connection stalled')));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        final wasStalled = _stalled != null;
        _stalled?.cancel();
        _stalled = null;
        if (wasStalled) _open?._recover();
      }
    };
  }

  static const stallGrace = Duration(seconds: 30);
  Timer? _stalled;
  bool _trickle = false;
  bool _remoteReady = false;
  final List<RTCIceCandidate> _pendingRemote = [];
  final _candidates = StreamController<String>.broadcast();

  @override
  Stream<String> get candidates => _candidates.stream;

  static const _label = 'nullpeer';
  static const _gatherTimeout = Duration(seconds: 4);
  static const _gatherQuiet = Duration(milliseconds: 500);
  void Function()? _settle;

  final RTCPeerConnection _connection;
  final _channel = Completer<PeerChannel>();
  _WebRtcChannel? _open;
  bool _closed = false;

  @override
  Future<PeerChannel> get channel => _channel.future;

  void _fail(Object error) {
    if (!_channel.isCompleted) _channel.completeError(error);
    _open?._markClosed();
  }

  void _adopt(RTCDataChannel raw) {
    if (raw.label != _label || _open != null) return;
    final channel = _WebRtcChannel(raw, _relayed);
    _open = channel;
    void ready() {
      if (!_channel.isCompleted) _channel.complete(channel);
    }

    if (raw.state == RTCDataChannelState.RTCDataChannelOpen) ready();
    raw.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen) ready();
      if (state == RTCDataChannelState.RTCDataChannelClosed) _fail(StateError('data channel closed'));
    };
  }

  Future<bool?> _relayed() async {
    if (_closed) return null;
    try {
      return relayedRoute([for (final report in await _connection.getStats()) (id: report.id, type: report.type, values: report.values)]);
    } on Object {
      return null;
    }
  }

  Future<String> _localDescription() async {
    final gathered = Completer<void>();
    _connection.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    if (_connection.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    Timer? quiet;
    _settle = () {
      quiet?.cancel();
      quiet = Timer(_gatherQuiet, () {
        if (!gathered.isCompleted) gathered.complete();
      });
    };
    await gathered.future.timeout(_gatherTimeout, onTimeout: () {});
    quiet?.cancel();
    _settle = null;
    if (_closed) throw const PeerSessionException('closed');
    final sdp = await localSdp(_connection);
    if (sdp == null || _closed) throw const PeerSessionException('missing local description');
    return CandidateFilter.sdp(sdp);
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    if (_closed) throw const PeerSessionException('closed');
    try {
      return await action();
    } on PeerSessionException {
      rethrow;
    } on Object catch (error) {
      throw PeerSessionException(_closed ? 'closed' : '$error');
    }
  }

  Future<String> _describe(RTCSessionDescription description) async {
    await _connection.setLocalDescription(description);
    if (_closed) throw const PeerSessionException('closed');
    if (!_trickle) return _localDescription();
    final sdp = await localSdp(_connection);
    if (sdp == null || _closed) throw const PeerSessionException('missing local description');
    return CandidateFilter.sdp(sdp);
  }

  Future<void> _setRemote(String sdp, String type) async {
    await _connection.setRemoteDescription(RTCSessionDescription(sdp, type));
    _remoteReady = true;
    final pending = [..._pendingRemote];
    _pendingRemote.clear();
    for (final candidate in pending) {
      try {
        await _connection.addCandidate(candidate);
      } on Object {
        continue;
      }
    }
  }

  @override
  Future<String> createOffer({bool trickle = false}) => _guard(() async {
    _trickle = trickle;
    _adopt(await _connection.createDataChannel(_label, RTCDataChannelInit()..ordered = true));
    return _describe(await _connection.createOffer());
  });

  @override
  Future<String> acceptOffer(String sdp, {bool trickle = false}) => _guard(() async {
    _trickle = _trickle || trickle;
    await _setRemote(sdp, 'offer');
    return _describe(await _connection.createAnswer());
  });

  @override
  Future<void> acceptAnswer(String sdp) => _guard(() => _setRemote(sdp, 'answer'));

  @override
  Future<String> restart() => _guard(() async {
    _trickle = true;
    _remoteReady = false;
    await _connection.restartIce();
    return _describe(
      await _connection.createOffer({
        'mandatory': {'IceRestart': true},
      }),
    );
  });

  @override
  Future<void> addCandidate(String candidate) => _guard(() async {
    final Object? decoded;
    try {
      decoded = jsonDecode(candidate);
    } on FormatException {
      return;
    }
    if (decoded is! Map || decoded['c'] is! String) return;
    final mid = decoded['m'];
    final index = decoded['i'];
    final ice = RTCIceCandidate(decoded['c'] as String, mid is String ? mid : null, index is int ? index : null);
    if (_remoteReady) {
      try {
        await _connection.addCandidate(ice);
        return;
      } on Object {
        if (_closed) return;
      }
    }
    if (_pendingRemote.length < 64) _pendingRemote.add(ice);
  });

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _stalled?.cancel();
    _fail(StateError('closed'));
    await _candidates.close();
    await releasePeerConnection(_connection);
  }
}

class _WebRtcChannel implements PeerChannel {
  _WebRtcChannel(this._raw, this._route) {
    _raw.onMessage = (message) {
      if (_frames.isClosed) return;
      _frames.add(message.isBinary ? message.binary : message.text);
    };
  }

  final RTCDataChannel _raw;
  final Future<bool?> Function() _route;
  final _frames = StreamController<Object>.broadcast();
  final _stalls = StreamController<void>.broadcast();
  final _recoveries = StreamController<void>.broadcast();
  final _closed = Completer<void>();
  bool _isStalled = false;

  void _stall() {
    _isStalled = true;
    if (!_stalls.isClosed) _stalls.add(null);
  }

  void _recover() {
    _isStalled = false;
    if (!_recoveries.isClosed) _recoveries.add(null);
  }

  void _markClosed() {
    if (!_closed.isCompleted) _closed.complete();
    if (!_frames.isClosed) _frames.close();
    if (!_stalls.isClosed) _stalls.close();
    if (!_recoveries.isClosed) _recoveries.close();
  }

  @override
  Stream<void> get stalls => _stalls.stream;

  @override
  Stream<void> get recoveries => _recoveries.stream;

  @override
  bool get stalled => _isStalled;

  @override
  Stream<Object> get frames => _frames.stream;

  @override
  Future<void> get closed => _closed.future;

  @override
  bool get isOpen => !_closed.isCompleted && _raw.state == RTCDataChannelState.RTCDataChannelOpen;

  @override
  int get bufferedAmount => _raw.bufferedAmount ?? 0;

  @override
  Future<int> queued() async {
    if (kIsWeb || _closed.isCompleted) return bufferedAmount;
    try {
      return await _raw.getBufferedAmount();
    } on Object {
      return bufferedAmount;
    }
  }

  @override
  Future<bool?> relayed() => _route();

  @override
  void sendText(String text) => _raw.send(RTCDataChannelMessage(text));

  @override
  void sendBinary(Uint8List bytes) => _raw.send(RTCDataChannelMessage.fromBinary(bytes));

  @override
  Future<void> close() async {
    _markClosed();
    await _raw.close();
  }
}

class PeerSessionException implements Exception {
  const PeerSessionException(this.reason);

  final String reason;

  @override
  String toString() => 'PeerSessionException: $reason';
}
