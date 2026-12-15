import 'dart:async';
import 'dart:convert';

typedef PeerVolume = ({double voice, double stream});

class PeerVolumes {
  PeerVolumes({String? saved, this.save}) {
    _load(saved);
  }

  static const double max = 2.0;
  static const PeerVolume normal = (voice: 1.0, stream: 1.0);

  final void Function(String encoded)? save;
  final Map<String, PeerVolume> _volumes = {};
  final _changes = StreamController<String>.broadcast();

  Stream<String> get changes => _changes.stream;

  PeerVolume of(String userId) => _volumes[userId] ?? normal;
  double voice(String userId) => of(userId).voice;
  double stream(String userId) => of(userId).stream;

  void setVoice(String userId, double value) => _set(userId, (voice: _clamp(value), stream: stream(userId)));

  void setStream(String userId, double value) => _set(userId, (voice: voice(userId), stream: _clamp(value)));

  void _set(String userId, PeerVolume next) {
    if (userId.isEmpty || of(userId) == next) return;
    if (next == normal) {
      _volumes.remove(userId);
    } else {
      _volumes[userId] = next;
    }
    save?.call(encode());
    if (!_changes.isClosed) _changes.add(userId);
  }

  String encode() => jsonEncode({
    for (final entry in _volumes.entries) entry.key: {'v': entry.value.voice, 's': entry.value.stream},
  });

  void _load(String? saved) {
    if (saved == null || saved.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(saved);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    for (final entry in decoded.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || value is! Map) continue;
      final voice = value['v'];
      final stream = value['s'];
      final volume = (voice: voice is num ? _clamp(voice.toDouble()) : 1.0, stream: stream is num ? _clamp(stream.toDouble()) : 1.0);
      if (volume != normal) _volumes[key] = volume;
    }
  }

  static double _clamp(double value) => value.isNaN ? 1.0 : value.clamp(0.0, max);

  Future<void> dispose() => _changes.close();
}
