enum CallKind {
  voice,
  video;

  static CallKind? fromWire(Object? value) => value is String ? values.asNameMap()[value] : null;
}

enum CallPhase { outgoing, incoming, connecting, active }

enum CallResult { answered, missed, declined, canceled }

typedef AudioDefaults = ({bool micOff, bool deafened});

enum CallEndReason { hangUp, remoteHangUp, declined, busy, noAnswer, canceled, answeredElsewhere, failed, unavailable }

class Call {
  const Call({
    required this.id,
    required this.peerId,
    required this.kind,
    required this.outgoing,
    required this.phase,
    this.peerDevice = '',
    this.startedAt = 0,
    this.micOff = false,
    this.cameraOff = true,
    this.screenSharing = false,
    this.deafened = false,
    this.remoteMicOff = false,
    this.remoteCameraOff = true,
    this.remoteScreenSharing = false,
    this.minimized = false,
  });

  final String id;
  final String peerId;
  final CallKind kind;
  final bool outgoing;
  final CallPhase phase;
  final String peerDevice;
  final int startedAt;
  final bool micOff;
  final bool cameraOff;
  final bool screenSharing;
  final bool deafened;
  final bool remoteMicOff;
  final bool remoteCameraOff;
  final bool remoteScreenSharing;
  final bool minimized;

  bool get ringing => phase == CallPhase.incoming;

  bool get live => phase == CallPhase.connecting || phase == CallPhase.active;

  bool get remoteVideo => !remoteCameraOff || remoteScreenSharing;

  bool get localVideo => !cameraOff || screenSharing;

  Call copyWith({
    CallPhase? phase,
    String? peerDevice,
    int? startedAt,
    bool? micOff,
    bool? cameraOff,
    bool? screenSharing,
    bool? deafened,
    bool? remoteMicOff,
    bool? remoteCameraOff,
    bool? remoteScreenSharing,
    bool? minimized,
  }) => Call(
    id: id,
    peerId: peerId,
    kind: kind,
    outgoing: outgoing,
    phase: phase ?? this.phase,
    peerDevice: peerDevice ?? this.peerDevice,
    startedAt: startedAt ?? this.startedAt,
    micOff: micOff ?? this.micOff,
    cameraOff: cameraOff ?? this.cameraOff,
    screenSharing: screenSharing ?? this.screenSharing,
    deafened: deafened ?? this.deafened,
    remoteMicOff: remoteMicOff ?? this.remoteMicOff,
    remoteCameraOff: remoteCameraOff ?? this.remoteCameraOff,
    remoteScreenSharing: remoteScreenSharing ?? this.remoteScreenSharing,
    minimized: minimized ?? this.minimized,
  );
}

class CallRecord {
  const CallRecord({
    required this.peerId,
    required this.outgoing,
    required this.kind,
    required this.result,
    required this.at,
    this.seconds = 0,
    this.count = 1,
    this.seen = false,
  });

  final String peerId;
  final bool outgoing;
  final CallKind kind;
  final CallResult result;
  final int at;
  final int seconds;
  final int count;
  final bool seen;

  static const maxRecords = 300;

  bool get missed => result == CallResult.missed;

  CallRecord asSeen() => CallRecord(peerId: peerId, outgoing: outgoing, kind: kind, result: result, at: at, seconds: seconds, count: count, seen: true);

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(at);

  Map<String, dynamic> toJson() => {
    'peer': peerId,
    'outgoing': outgoing,
    'kind': kind.name,
    'result': result.name,
    'at': at,
    if (seconds > 0) 'seconds': seconds,
    if (count > 1) 'count': count,
    if (seen) 'seen': true,
  };

  static CallRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final peer = json['peer'];
    final outgoing = json['outgoing'];
    final kind = CallKind.fromWire(json['kind']);
    final result = CallResult.values.asNameMap()[json['result']];
    final at = json['at'];
    final seconds = json['seconds'] ?? 0;
    final count = json['count'] ?? 1;
    if (peer is! String ||
        peer.isEmpty ||
        peer.length > 64 ||
        outgoing is! bool ||
        kind == null ||
        result == null ||
        at is! int ||
        seconds is! int ||
        count is! int) {
      return null;
    }
    return CallRecord(
      peerId: peer,
      outgoing: outgoing,
      kind: kind,
      result: result,
      at: at,
      seconds: seconds.clamp(0, 1 << 30),
      count: count.clamp(1, 999),
      seen: json['seen'] == true,
    );
  }
}
