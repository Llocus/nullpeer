import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'peer_link.dart';

class WebRtcConnector implements PeerConnector {
  const WebRtcConnector();

  @override
  Future<PeerSession> open(IceConfig ice) async {
    final connection = await createPeerConnection({
      'iceServers': [
        if (ice.urls.isNotEmpty) {'urls': ice.urls, 'username': ?ice.username, 'credential': ?ice.credential},
      ],
      'sdpSemantics': 'unified-plan',
    });
    return _WebRtcSession(connection);
  }
}

class _WebRtcSession implements PeerSession {
  _WebRtcSession(this._connection) {
    _connection.onDataChannel = _adopt;
    _connection.onConnectionState = (state) {
      _stalled?.cancel();
      _stalled = null;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed || state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _fail(StateError('peer connection $state'));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _open?._stall();
        _stalled = Timer(_stallTimeout, () => _fail(StateError('peer connection stalled')));
      }
    };
  }

  static const _stallTimeout = Duration(seconds: 8);
  Timer? _stalled;

  static const _label = 'nullpeer';
  static const _gatherTimeout = Duration(seconds: 4);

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
    final channel = _WebRtcChannel(raw);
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

  Future<String> _localDescription() async {
    final gathered = Completer<void>();
    _connection.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    if (_connection.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    await gathered.future.timeout(_gatherTimeout, onTimeout: () {});
    final description = await _connection.getLocalDescription();
    final sdp = description?.sdp;
    if (sdp == null || _closed) throw const PeerSessionException('missing local description');
    return sdp;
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

  @override
  Future<String> createOffer() => _guard(() async {
    _adopt(await _connection.createDataChannel(_label, RTCDataChannelInit()..ordered = true));
    await _connection.setLocalDescription(await _connection.createOffer());
    return _localDescription();
  });

  @override
  Future<String> acceptOffer(String sdp) => _guard(() async {
    await _connection.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
    await _connection.setLocalDescription(await _connection.createAnswer());
    return _localDescription();
  });

  @override
  Future<void> acceptAnswer(String sdp) => _guard(() => _connection.setRemoteDescription(RTCSessionDescription(sdp, 'answer')));

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _stalled?.cancel();
    _fail(StateError('closed'));
    await _connection.close();
    await _connection.dispose();
  }
}

class _WebRtcChannel implements PeerChannel {
  _WebRtcChannel(this._raw) {
    _raw.onMessage = (message) {
      if (_frames.isClosed) return;
      _frames.add(message.isBinary ? message.binary : message.text);
    };
  }

  final RTCDataChannel _raw;
  final _frames = StreamController<Object>.broadcast();
  final _stalls = StreamController<void>.broadcast();
  final _closed = Completer<void>();

  void _stall() {
    if (!_stalls.isClosed) _stalls.add(null);
  }

  void _markClosed() {
    if (!_closed.isCompleted) _closed.complete();
    if (!_frames.isClosed) _frames.close();
    if (!_stalls.isClosed) _stalls.close();
  }

  @override
  Stream<void> get stalls => _stalls.stream;

  @override
  Stream<Object> get frames => _frames.stream;

  @override
  Future<void> get closed => _closed.future;

  @override
  bool get isOpen => !_closed.isCompleted && _raw.state == RTCDataChannelState.RTCDataChannelOpen;

  @override
  int get bufferedAmount => _raw.bufferedAmount ?? 0;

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
