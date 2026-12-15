import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

class RealtimeEvent {
  const RealtimeEvent({required this.type, this.senderId = '', this.targetId = '', this.senderDeviceId = '', this.targetDeviceId = '', this.payload});

  final String type;
  final String senderId;
  final String targetId;
  final String senderDeviceId;
  final String targetDeviceId;
  final Object? payload;

  Map<String, dynamic> get data => payload is Map ? (payload as Map).cast<String, dynamic>() : const {};

  factory RealtimeEvent.fromJson(Map<String, dynamic> json) => RealtimeEvent(
    type: json['type'] as String? ?? '',
    senderId: json['sender_id'] as String? ?? '',
    targetId: json['target_id'] as String? ?? '',
    senderDeviceId: json['sender_device_id'] as String? ?? '',
    targetDeviceId: json['target_device_id'] as String? ?? '',
    payload: json['payload'],
  );

  Map<String, dynamic> toJson() => {
    'type': type,
    if (targetId.isNotEmpty) 'target_id': targetId,
    if (targetDeviceId.isNotEmpty) 'target_device_id': targetDeviceId,
    if (payload != null) 'payload': payload,
  };
}

enum RealtimeStatus { disconnected, connecting, connected, unauthorized, revoked }

typedef ChannelConnector = WebSocketChannel Function(Uri uri);

abstract interface class RealtimeTransport {
  Stream<RealtimeEvent> get events;
  Stream<RealtimeStatus> get statusChanges;
  bool get isConnected;
  bool send(String type, {String targetId, String targetDeviceId, Object? payload});
  void setPresence(String value);
  void reach(String userId, {bool retry = false});
}

class RealtimeClient implements RealtimeTransport {
  RealtimeClient({
    required this.uri,
    required this.token,
    required this.deviceId,
    this.presence = 'online',
    ChannelConnector? connector,
    this.refreshGrace = const Duration(seconds: 4),
    this.attemptTimeout = const Duration(seconds: 6),
  }) : _connector = connector ?? WebSocketChannel.connect;

  final Uri uri;
  final String Function() token;
  final String deviceId;
  String presence;
  final ChannelConnector _connector;

  static const foregroundHeartbeat = Duration(seconds: 25);
  static const backgroundHeartbeat = Duration(minutes: 3);
  static const foregroundRetryCap = 30;
  static const backgroundRetryCap = 300;

  final _events = StreamController<RealtimeEvent>.broadcast();
  final _status = StreamController<RealtimeStatus>.broadcast();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeat;
  Timer? _retry;
  int _attempts = 0;
  bool _disposed = false;
  RealtimeStatus _current = RealtimeStatus.disconnected;
  bool _background = false;

  bool get background => _background;

  set background(bool value) {
    if (_background == value) return;
    _background = value;
    if (!value && _retry != null) {
      _retry?.cancel();
      _retry = null;
      _attempts = 0;
      unawaited(connect());
    }
    if (!isConnected) return;
    _write(RealtimeEvent(type: 'background', payload: {'on': value}));
    if (!value) _write(const RealtimeEvent(type: 'sync_presence'));
    _startHeartbeat();
  }

  @override
  Stream<RealtimeEvent> get events => _events.stream;
  @override
  Stream<RealtimeStatus> get statusChanges => _status.stream;
  RealtimeStatus get status => _current;
  @override
  bool get isConnected => _current == RealtimeStatus.connected;

  void _setStatus(RealtimeStatus value) {
    if (_current == value || _status.isClosed) return;
    _current = value;
    _statusAt = DateTime.now();
    _status.add(value);
  }

  Future<void> connect() async {
    if (_disposed || _channel != null) return;
    if (_current == RealtimeStatus.unauthorized || _current == RealtimeStatus.revoked) return;
    _setStatus(RealtimeStatus.connecting);
    WebSocketChannel? channel;
    try {
      channel = _connector(uri);
      _channel = channel;
      await (_background ? channel.ready : channel.ready.timeout(attemptTimeout));
      if (_channel != channel) return;
      _subscription = channel.stream.listen(_onData, onDone: _onClosed, onError: (_) => _onClosed());
      _write(RealtimeEvent(type: 'auth', payload: {'token': token(), 'device_id': deviceId, 'status': presence}));
    } on TimeoutException {
      if (_channel != channel) return;
      _close();
      _setStatus(RealtimeStatus.disconnected);
      _retry?.cancel();
      _retry = Timer(const Duration(milliseconds: 500), () {
        _retry = null;
        connect();
      });
    } on Object {
      if (_channel == channel) _onClosed();
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final event = RealtimeEvent.fromJson(decoded.cast<String, dynamic>());
    switch (event.type) {
      case 'ready':
        _attempts = 0;
        if (_background) _write(const RealtimeEvent(type: 'background', payload: {'on': true}));
        _setStatus(RealtimeStatus.connected);
        _startHeartbeat();
      case 'error':
        final code = event.data['error_code'];
        _setStatus(code == 'ERR_DEVICE_REVOKED' ? RealtimeStatus.revoked : RealtimeStatus.unauthorized);
        _close();
        return;
      case 'device_revoked':
        if (event.data['device_id'] == deviceId) {
          _setStatus(RealtimeStatus.revoked);
          _close();
          return;
        }
    }
    if (!_events.isClosed) _events.add(event);
  }

  void _onClosed() {
    _close();
    if (_disposed || _current == RealtimeStatus.unauthorized || _current == RealtimeStatus.revoked) return;
    _setStatus(RealtimeStatus.disconnected);
    _scheduleRetry();
  }

  void _close() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    channel?.sink.close();
  }

  final Duration refreshGrace;
  final Duration attemptTimeout;
  DateTime _statusAt = DateTime.now();

  void refresh() {
    if (_current == RealtimeStatus.connecting || _current == RealtimeStatus.connected) {
      if (DateTime.now().difference(_statusAt) < refreshGrace) return;
    }
    networkChanged();
  }

  void networkChanged() {
    if (_disposed || _current == RealtimeStatus.unauthorized || _current == RealtimeStatus.revoked) return;
    _retry?.cancel();
    _retry = null;
    _attempts = 0;
    if (_channel != null) {
      _close();
      _setStatus(RealtimeStatus.disconnected);
    }
    unawaited(connect());
  }

  void _scheduleRetry() {
    if (_retry != null) return;
    _attempts++;
    final seconds = min(_background ? backgroundRetryCap : foregroundRetryCap, 1 << min(_attempts, 9));
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      connect();
    });
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(_background ? backgroundHeartbeat : foregroundHeartbeat, (_) => _write(const RealtimeEvent(type: 'ping')));
  }

  void _write(RealtimeEvent event) {
    final channel = _channel;
    if (channel == null) return;
    channel.sink.add(jsonEncode(event.toJson()));
  }

  @override
  bool send(String type, {String targetId = '', String targetDeviceId = '', Object? payload}) {
    if (!isConnected) return false;
    _write(RealtimeEvent(type: type, targetId: targetId, targetDeviceId: targetDeviceId, payload: payload));
    return true;
  }

  @override
  void setPresence(String value) {
    presence = value;
    send('set_status', payload: {'status': value});
  }

  @override
  void reach(String userId, {bool retry = false}) {}

  Future<void> dispose() async {
    _disposed = true;
    _retry?.cancel();
    _close();
    await _events.close();
    await _status.close();
  }
}
