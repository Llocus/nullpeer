import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/realtime/realtime_client.dart';
import '../../chat/services/key_directory.dart';
import '../../chat/services/message_cipher.dart';

typedef CallPeer = (String userId, String deviceId);

class SoundboardService {
  SoundboardService({required this.userId, required this._transport, required this._keys, required this._cipher, required this.peers, required this.onPlay}) {
    _subscription = _transport.events.listen(_onEvent);
  }

  static const playType = 'call_sfx';
  static const partType = 'call_sfx_part';
  static const wantType = 'call_sfx_want';
  static const maxBytes = 1 << 20;
  static const linkWait = Duration(seconds: 12);
  static const partBytes = 96 << 10;
  static const _cacheLimit = 24;
  static final _hashPattern = RegExp(r'^[0-9a-f]{64}$');

  final String userId;
  final RealtimeTransport _transport;
  final KeyDirectory _keys;
  final MessageCipher _cipher;
  final List<CallPeer> Function() peers;
  final void Function(Uint8List bytes, String name, String from) onPlay;
  late final StreamSubscription<RealtimeEvent> _subscription;
  final Map<String, (Uint8List, String)> _sounds = {};
  final Map<String, Set<CallPeer>> _delivered = {};
  final Map<String, _Incoming> _incoming = {};
  final Map<String, (String, int)> _lastPlay = {};

  static String hashOf(Uint8List bytes) => sha256.convert(bytes).toString();

  bool _disposed = false;

  Future<bool> play(Uint8List bytes, String name) async {
    if (_disposed || bytes.isEmpty || bytes.length > maxBytes) return false;
    final hash = hashOf(bytes);
    _remember(hash, bytes, name);
    final targets = peers();
    final delivered = _delivered.putIfAbsent(hash, () => {});
    for (final peer in targets) {
      if (!delivered.contains(peer)) {
        await _sendParts(peer, hash, bytes, name);
        delivered.add(peer);
      }
      unawaited(_send(peer, playType, {'hash': hash, 'name': name}));
    }
    return true;
  }

  void forgetPeers() => _delivered.clear();

  Future<void> dispose() async {
    _disposed = true;
    await _subscription.cancel();
    _sounds.clear();
    _incoming.clear();
  }

  void _remember(String hash, Uint8List bytes, String name) {
    _sounds.remove(hash);
    _sounds[hash] = (bytes, name);
    while (_sounds.length > _cacheLimit) {
      _sounds.remove(_sounds.keys.first);
    }
  }

  Future<void> _sendParts(CallPeer peer, String hash, Uint8List bytes, String name) async {
    final total = (bytes.length + partBytes - 1) ~/ partBytes;
    for (var index = 0; index < total; index++) {
      final end = (index + 1) * partBytes > bytes.length ? bytes.length : (index + 1) * partBytes;
      await _send(peer, partType, {
        'hash': hash,
        'name': name,
        'index': index,
        'total': total,
        'size': bytes.length,
        'data': base64Encode(bytes.sublist(index * partBytes, end)),
      });
    }
  }

  Future<bool> _send(CallPeer peer, String type, Map<String, dynamic> body) async {
    try {
      final target = await _keys.device(peer.$1, peer.$2);
      if (target == null) return false;
      final payload = await _cipher.encrypt(peer.$1, target, body);
      if (_transport.send(type, targetId: peer.$1, targetDeviceId: peer.$2, payload: payload)) return true;
      _transport.reach(peer.$1);
      await _transport.events
          .firstWhere((event) => event.type == 'peer_ready' && event.senderId == peer.$1 && event.senderDeviceId == peer.$2)
          .timeout(linkWait);
      return _transport.send(type, targetId: peer.$1, targetDeviceId: peer.$2, payload: payload);
    } on TimeoutException {
      return false;
    } on StateError {
      return false;
    } on Exception {
      return false;
    }
  }

  Future<void> _onEvent(RealtimeEvent event) async {
    if (event.type != playType && event.type != partType && event.type != wantType) return;
    final peer = (event.senderId, event.senderDeviceId);
    if (!peers().contains(peer)) return;
    final Map<String, dynamic>? body;
    try {
      final sender = await _keys.device(event.senderId, event.senderDeviceId);
      if (sender == null) return;
      body = await _cipher.decrypt(event.senderId, sender, event.payload);
    } on Exception {
      return;
    }
    if (body == null) return;
    final hash = body['hash'];
    if (hash is! String || !_hashPattern.hasMatch(hash)) return;
    final name = body['name'] is String ? (body['name'] as String) : '';
    final label = name.length > 80 ? name.substring(0, 80) : name;
    switch (event.type) {
      case playType:
        final sound = _sounds[hash];
        if (sound == null) {
          _lastPlay[hash] = (event.senderId, DateTime.now().millisecondsSinceEpoch);
          if (!_incoming.containsKey(hash)) unawaited(_send(peer, wantType, {'hash': hash}));
          return;
        }
        onPlay(sound.$1, sound.$2, event.senderId);
      case partType:
        _onPart(hash, label, body, event.senderId);
      case wantType:
        final sound = _sounds[hash];
        if (sound == null) return;
        await _sendParts(peer, hash, sound.$1, sound.$2);
        _delivered.putIfAbsent(hash, () => {}).add(peer);
    }
  }

  void _onPart(String hash, String name, Map<String, dynamic> body, String from) {
    if (_sounds.containsKey(hash)) return;
    final index = body['index'];
    final total = body['total'];
    final size = body['size'];
    final data = body['data'];
    if (index is! int || total is! int || size is! int || data is! String) return;
    if (size <= 0 || size > maxBytes || total != (size + partBytes - 1) ~/ partBytes || index < 0 || index >= total) return;
    final incoming = _incoming.putIfAbsent(hash, () => _Incoming(total, size));
    if (incoming.total != total || incoming.size != size) return;
    final Uint8List bytes;
    try {
      bytes = base64Decode(data);
    } on FormatException {
      return;
    }
    incoming.parts[index] = bytes;
    if (incoming.parts.length < total) return;
    final builder = BytesBuilder(copy: false);
    for (var part = 0; part < total; part++) {
      builder.add(incoming.parts[part]!);
    }
    final whole = builder.takeBytes();
    _incoming.remove(hash);
    if (whole.length != size || hashOf(whole) != hash) return;
    _remember(hash, whole, name);
    final pending = _lastPlay.remove(hash);
    if (pending != null && DateTime.now().millisecondsSinceEpoch - pending.$2 < 15000) onPlay(whole, name, pending.$1);
  }
}

class _Incoming {
  _Incoming(this.total, this.size);

  final int total;
  final int size;
  final Map<int, Uint8List> parts = {};
}
