import 'dart:async';
import 'dart:typed_data';

import 'package:nullpeer/core/realtime/peer_link.dart';
import 'package:nullpeer/core/realtime/realtime_client.dart';

class LoopbackNetwork {
  final Map<String, LoopbackSession> _offers = {};
  var _next = 0;
  bool blocked = false;
  final channels = <LoopbackChannel>[];

  void silenceAll() {
    for (final channel in channels) {
      channel.silent = true;
    }
  }
}

class LoopbackConnector implements PeerConnector {
  LoopbackConnector(this.network);

  final LoopbackNetwork network;
  final opened = <IceConfig>[];

  @override
  Future<PeerSession> open(IceConfig ice) async {
    opened.add(ice);
    return LoopbackSession(network);
  }
}

class LoopbackSession implements PeerSession {
  LoopbackSession(this._network) {
    _network.channels.add(_local);
  }

  final LoopbackNetwork _network;
  final _channel = Completer<PeerChannel>();
  final LoopbackChannel _local = LoopbackChannel();
  LoopbackSession? _remote;

  @override
  Future<PeerChannel> get channel => _channel.future;

  @override
  Future<String> createOffer() async {
    final id = 'offer-${_network._next++}';
    _network._offers[id] = this;
    return id;
  }

  @override
  Future<String> acceptOffer(String sdp) async {
    final offerer = _network._offers.remove(sdp);
    if (offerer == null) throw StateError('unknown offer');
    _remote = offerer;
    offerer._remote = this;
    return 'answer-$sdp';
  }

  @override
  Future<void> acceptAnswer(String sdp) async {
    final remote = _remote;
    if (remote == null || _network.blocked) return;
    _local._peer = remote._local;
    remote._local._peer = _local;
    _channel.complete(_local);
    remote._channel.complete(remote._local);
  }

  @override
  Future<void> close() async {
    if (!_channel.isCompleted) _channel.completeError(StateError('closed'));
    await _local.close();
  }
}

class LoopbackChannel implements PeerChannel {
  LoopbackChannel? _peer;
  bool silent = false;
  final _frames = StreamController<Object>.broadcast();
  final _stalls = StreamController<void>.broadcast();
  final _closed = Completer<void>();

  @override
  Stream<Object> get frames => _frames.stream;

  @override
  Stream<void> get stalls => _stalls.stream;

  void stall() => _stalls.add(null);

  @override
  Future<void> get closed => _closed.future;

  @override
  bool get isOpen => !_closed.isCompleted && _peer != null;

  int buffered = 0;

  @override
  int get bufferedAmount => buffered;

  void _deliver(Object frame) {
    final peer = _peer;
    if (peer == null || peer._frames.isClosed || silent || peer.silent) return;
    scheduleMicrotask(() {
      if (!peer._frames.isClosed) peer._frames.add(frame);
    });
  }

  @override
  void sendText(String text) => _deliver(text);

  @override
  void sendBinary(Uint8List bytes) => _deliver(Uint8List.fromList(bytes));

  @override
  Future<void> close() async {
    if (_closed.isCompleted) return;
    _closed.complete();
    await _frames.close();
    final peer = _peer;
    _peer = null;
    await peer?.close();
  }
}

class RelayHub {
  final Map<String, RelayEndpoint> _endpoints = {};
  final relayed = <RealtimeEvent>[];

  RelayEndpoint join(String userId, String deviceId) => _endpoints['$userId|$deviceId'] = RelayEndpoint._(this, userId, deviceId);
}

class RelayEndpoint implements RealtimeTransport {
  RelayEndpoint._(this._hub, this.userId, this.deviceId);

  final RelayHub _hub;
  final String userId;
  final String deviceId;
  final _events = StreamController<RealtimeEvent>.broadcast();
  final _status = StreamController<RealtimeStatus>.broadcast();
  final hints = <String>[];
  bool connected = true;

  @override
  Stream<RealtimeEvent> get events => _events.stream;

  @override
  Stream<RealtimeStatus> get statusChanges => _status.stream;

  @override
  bool get isConnected => connected;

  void inject(RealtimeEvent event) => _events.add(event);

  @override
  bool send(String type, {String targetId = '', String targetDeviceId = '', Object? payload}) {
    if (!connected) return false;
    if (type == 'message_hint') {
      hints.add(targetId);
      return true;
    }
    if (type != 'p2p_signal' && type != 'call_request') return true;
    final event = RealtimeEvent(type: type, senderId: userId, senderDeviceId: deviceId, targetId: targetId, targetDeviceId: targetDeviceId, payload: payload);
    _hub.relayed.add(event);
    for (final endpoint in _hub._endpoints.values) {
      if (endpoint.userId == targetId && (targetDeviceId.isEmpty || endpoint.deviceId == targetDeviceId) && endpoint != this) {
        scheduleMicrotask(() => endpoint._events.add(event));
      }
    }
    return true;
  }

  @override
  void setPresence(String value) {}

  @override
  void reach(String userId, {bool retry = false}) {}
}
