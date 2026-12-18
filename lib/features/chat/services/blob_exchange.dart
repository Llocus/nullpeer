import 'dart:async';
import 'dart:typed_data';

import '../../../core/crypto/kdf.dart';
import '../../../core/crypto/segmented_media.dart';
import '../../../core/platform/network_cost.dart';
import '../../../core/storage/blob_store.dart';
import '../../../core/storage/media_vault.dart';
import '../../media/services/transfer_profile.dart';
import 'peer_transport.dart';

class _Incoming {
  _Incoming(this.blobId, this.userId, this.deviceId, {this.exact});

  final String blobId;
  final String userId;
  final String deviceId;
  final int? exact;
  bool busy = false;
  final builder = BytesBuilder(copy: false);
  final done = Completer<Uint8List?>();
  int expected = -1;
}

class BlobProgress {
  const BlobProgress(this.blobId, this.received, this.expected);

  final String blobId;
  final int received;
  final int expected;
}

class BlobExchange {
  BlobExchange(this._transport, this._store, {this.maxSize = (64 << 20) + 64, Future<bool> Function()? metered}) : _metered = metered ?? NetworkCost.metered {
    _subscription = _transport.control.listen(_onFrame);
  }

  final Future<bool> Function() _metered;
  TransferLevel level = TransferLevel.max;

  Future<TransferProfile> profile() async => TransferProfile.of(level, metered: await _metered());
  final Map<(String, String), DateTime> _busyUntil = {};
  static const busyMemory = Duration(minutes: 2);

  static const chunkSize = 64 << 10;
  static const checkQueueEvery = 512 << 10;
  static const linkWait = Duration(seconds: 12);
  static const stallTimeout = Duration(seconds: 30);
  static const maxSegmentsPerRequest = 16;
  static final _idPattern = RegExp(r'^[0-9a-f]{32}$');

  final PeerTransport _transport;
  final BlobSource _store;
  final int maxSize;
  final Map<String, _Incoming> _incoming = {};
  final Map<String, Future<void>> _serving = {};
  final Set<String> _stopped = {};
  final Set<String> _aborted = {};
  final _progress = StreamController<BlobProgress>.broadcast();
  late final StreamSubscription<PeerFrame> _subscription;

  static Uint8List _idBytes(String id) =>
      Uint8List.fromList([for (var index = 0; index < 32; index += 2) int.parse(id.substring(index, index + 2), radix: 16)]);

  static String _idText(Uint8List bytes) => bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  Stream<BlobProgress> get progress => _progress.stream;

  void cancel(String blobId) {
    _aborted.add(blobId);
    for (final entry in _incoming.entries.where((entry) => entry.value.blobId == blobId).toList()) {
      _transport.sendControl(entry.value.userId, entry.value.deviceId, 'blob_cancel', {'blob': blobId});
      _finish(entry.key, null);
    }
  }

  void resume(String blobId) => _aborted.remove(blobId);

  Future<Uint8List?> fetchManifest(String blobId, Iterable<String> holders, int segments) =>
      _fetchPart(blobId, holders, {'part': 'manifest'}, segments * SegmentedMedia.hashLength);

  Future<Uint8List?> fetchSegments(String blobId, Iterable<String> holders, int size, int from, int count) {
    var expected = 0;
    for (var index = from; index < from + count; index++) {
      expected += SegmentedMedia.sealedLength(size, index);
    }
    return _fetchPart(blobId, holders, {'part': 'segments', 'from': from, 'count': count}, expected);
  }

  Future<Uint8List?> _fetchPart(String blobId, Iterable<String> holders, Map<String, Object> part, int exact) async {
    if (!_idPattern.hasMatch(blobId) || _aborted.contains(blobId)) return null;
    return _fromHolders(blobId, holders, (holder, device, defer) {
      final rid = Kdf.randomBytes(16).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      return _request(blobId, holder, device, rid: rid, extra: part, exact: exact, defer: defer);
    });
  }

  Future<Uint8List?> fetch(String blobId, Iterable<String> holders) async {
    if (!_idPattern.hasMatch(blobId)) return null;
    _aborted.remove(blobId);
    return _fromHolders(blobId, holders, (holder, device, defer) => _request(blobId, holder, device, defer: defer));
  }

  Future<Uint8List?> _fromHolders(
    String blobId,
    Iterable<String> holders,
    Future<(Uint8List?, bool)> Function(String holder, String device, bool defer) ask,
  ) async {
    final unique = holders.toSet();
    for (final holder in unique) {
      _transport.reach(holder);
    }
    final busy = <(String, String)>[];
    for (final holder in unique) {
      for (final device in await _waitForDevices(holder)) {
        if (_aborted.contains(blobId)) return null;
        final until = _busyUntil[(holder, device)];
        if (until != null && until.isAfter(DateTime.now())) {
          busy.add((holder, device));
          continue;
        }
        final (bytes, deferred) = await ask(holder, device, true);
        if (bytes != null) return bytes;
        if (deferred) {
          _busyUntil[(holder, device)] = DateTime.now().add(busyMemory);
          busy.add((holder, device));
        }
      }
      if (_aborted.contains(blobId)) return null;
    }
    for (final (holder, device) in busy) {
      if (_aborted.contains(blobId)) return null;
      final (bytes, _) = await ask(holder, device, false);
      if (bytes != null) return bytes;
    }
    return null;
  }

  Future<List<String>> _waitForDevices(String holder) async {
    final open = _transport.openDevices(holder);
    if (open.isNotEmpty) return open;
    try {
      await _transport.peerReady.firstWhere((user) => user == holder).timeout(linkWait);
    } on TimeoutException {
      return const [];
    } on StateError {
      return const [];
    }
    return _transport.openDevices(holder);
  }

  Future<(Uint8List?, bool)> _request(
    String blobId,
    String holder,
    String device, {
    String? rid,
    Map<String, Object> extra = const {},
    int? exact,
    bool defer = false,
  }) async {
    final key = rid ?? blobId;
    final running = _incoming[key];
    if (running != null) return (await running.done.future, false);
    final incoming = _Incoming(blobId, holder, device, exact: exact);
    _incoming[key] = incoming;
    if (!_transport.sendControl(holder, device, 'blob_request', {'blob': blobId, 'rid': ?rid, if (defer) 'defer': true, ...extra})) {
      _incoming.remove(key);
      return (null, false);
    }
    var received = -1;
    while (!incoming.done.isCompleted) {
      try {
        final bytes = await incoming.done.future.timeout(stallTimeout);
        return (bytes, incoming.busy);
      } on TimeoutException {
        if (incoming.builder.length == received) {
          _incoming.remove(key);
          return (null, false);
        }
        received = incoming.builder.length;
      }
    }
    return (await incoming.done.future, incoming.busy);
  }

  void _finish(String blobId, Uint8List? bytes) {
    final incoming = _incoming.remove(blobId);
    if (incoming != null && !incoming.done.isCompleted) incoming.done.complete(bytes);
  }

  void _onFrame(PeerFrame frame) {
    final binary = frame.binary;
    if (binary != null) {
      if (binary.length <= 16) return;
      final key = _idText(Uint8List.sublistView(binary, 0, 16));
      final incoming = _incoming[key];
      if (incoming == null || incoming.userId != frame.userId || incoming.deviceId != frame.deviceId || incoming.expected < 0) return;
      final before = incoming.builder.length;
      incoming.builder.add(Uint8List.sublistView(binary, 16));
      final after = incoming.builder.length;
      if (after > incoming.expected) {
        _finish(key, null);
      } else if (incoming.exact == null && (before ~/ (256 << 10) != after ~/ (256 << 10) || after == incoming.expected)) {
        if (!_progress.isClosed) _progress.add(BlobProgress(incoming.blobId, after, incoming.expected));
      }
      return;
    }
    final blobId = frame.data['blob'];
    if (blobId is! String || !_idPattern.hasMatch(blobId)) return;
    final rid = frame.data['rid'];
    if (rid != null && (rid is! String || !_idPattern.hasMatch(rid))) return;
    if (frame.type == 'blob_cancel') {
      _stopped.add('${frame.userId}|${frame.deviceId}|$blobId');
      return;
    }
    if (frame.type == 'blob_request') {
      final key = '${frame.userId}|${frame.deviceId}';
      _serving[key] = (_serving[key] ?? Future.value()).then((_) {
        _stopped.remove('$key|$blobId');
        return _serve(blobId, frame.userId, frame.deviceId, rid as String?, frame.data);
      });
      return;
    }
    final key = rid as String? ?? blobId;
    final incoming = _incoming[key];
    if (incoming == null || incoming.userId != frame.userId || incoming.deviceId != frame.deviceId || incoming.blobId != blobId) return;
    switch (frame.type) {
      case 'blob_begin':
        final size = frame.data['size'];
        final exact = incoming.exact;
        if (size is! int || size <= 0 || size > maxSize || incoming.expected >= 0 || (exact != null && size != exact)) {
          _finish(key, null);
        } else {
          incoming.expected = size;
          if (exact == null && !_progress.isClosed) _progress.add(BlobProgress(blobId, 0, size));
        }
      case 'blob_end':
        if (incoming.expected < 0) return;
        final bytes = incoming.builder.takeBytes();
        _finish(key, bytes.length == incoming.expected ? bytes : null);
      case 'blob_missing':
        _finish(key, null);
      case 'blob_busy':
        incoming.busy = true;
        _finish(key, null);
    }
  }

  Future<Uint8List?> _read(String blobId, Map<String, dynamic> request) async {
    final store = _store;
    final part = request['part'];
    if (part == null) return store.get(blobId);
    if (store is! SegmentSource) return null;
    final source = store as SegmentSource;
    if (part == 'manifest') return source.manifest(blobId);
    final from = request['from'];
    final count = request['count'];
    if (part != 'segments' || from is! int || count is! int || count <= 0 || count > maxSegmentsPerRequest) return null;
    return source.sealedSegments(blobId, from, count);
  }

  Future<void> _serve(String blobId, String user, String device, String? rid, Map<String, dynamic> request) async {
    final Uint8List? bytes;
    final reply = {'blob': blobId, 'rid': ?rid};
    final metered = await _metered();
    if (request['defer'] == true && metered) {
      _transport.sendControl(user, device, 'blob_busy', reply);
      return;
    }
    final highWater = TransferProfile.of(level, metered: metered).highWater;
    try {
      bytes = rid == null && request['part'] != null ? null : await _read(blobId, request);
    } on Exception {
      _transport.sendControl(user, device, 'blob_missing', reply);
      return;
    }
    if (bytes == null) {
      _transport.sendControl(user, device, 'blob_missing', reply);
      return;
    }
    if (!_transport.sendControl(user, device, 'blob_begin', {...reply, 'size': bytes.length})) return;
    final header = _idBytes(rid ?? blobId);
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = offset + chunkSize > bytes.length ? bytes.length : offset + chunkSize;
      final chunk = Uint8List(16 + end - offset)
        ..setRange(0, 16, header)
        ..setRange(16, 16 + end - offset, bytes, offset);
      if (_stopped.remove('$user|$device|$blobId') || !_transport.sendBinary(user, device, chunk)) return;
      if (end % checkQueueEvery != 0 && end != bytes.length) continue;
      var waited = 0;
      while (await _transport.queued(user, device) > highWater) {
        await Future<void>.delayed(const Duration(milliseconds: 4));
        if ((waited += 4) > stallTimeout.inMilliseconds || _transport.openDevices(user).isEmpty) return;
      }
    }
    _transport.sendControl(user, device, 'blob_end', reply);
  }

  Future<void> dispose() async {
    await _subscription.cancel();
    await _progress.close();
    for (final key in _incoming.keys.toList()) {
      _finish(key, null);
    }
  }
}
