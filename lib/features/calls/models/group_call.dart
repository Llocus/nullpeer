import 'call.dart';

class GroupParticipant {
  const GroupParticipant({
    required this.userId,
    required this.deviceId,
    this.connected = false,
    this.micOff = false,
    this.cameraOff = true,
    this.screenSharing = false,
  });

  final String userId;
  final String deviceId;
  final bool connected;
  final bool micOff;
  final bool cameraOff;
  final bool screenSharing;

  String get key => '$userId|$deviceId';

  bool get video => !cameraOff || screenSharing;

  GroupParticipant copyWith({bool? connected, bool? micOff, bool? cameraOff, bool? screenSharing}) => GroupParticipant(
    userId: userId,
    deviceId: deviceId,
    connected: connected ?? this.connected,
    micOff: micOff ?? this.micOff,
    cameraOff: cameraOff ?? this.cameraOff,
    screenSharing: screenSharing ?? this.screenSharing,
  );
}

class GroupCall {
  const GroupCall({
    required this.id,
    required this.groupId,
    required this.kind,
    required this.inviter,
    this.joined = false,
    this.startedAt = 0,
    this.participants = const {},
    this.micOff = false,
    this.cameraOff = true,
    this.screenSharing = false,
    this.deafened = false,
  });

  static const maxParticipants = 8;

  final String id;
  final String groupId;
  final CallKind kind;
  final String inviter;
  final bool joined;
  final int startedAt;
  final Map<String, GroupParticipant> participants;
  final bool micOff;
  final bool cameraOff;
  final bool screenSharing;
  final bool deafened;

  bool get ringing => !joined;

  bool get localVideo => !cameraOff || screenSharing;

  int get connectedCount => participants.values.where((participant) => participant.connected).length;

  GroupCall copyWith({
    bool? joined,
    int? startedAt,
    Map<String, GroupParticipant>? participants,
    bool? micOff,
    bool? cameraOff,
    bool? screenSharing,
    bool? deafened,
  }) => GroupCall(
    id: id,
    groupId: groupId,
    kind: kind,
    inviter: inviter,
    joined: joined ?? this.joined,
    startedAt: startedAt ?? this.startedAt,
    participants: participants ?? this.participants,
    micOff: micOff ?? this.micOff,
    cameraOff: cameraOff ?? this.cameraOff,
    screenSharing: screenSharing ?? this.screenSharing,
    deafened: deafened ?? this.deafened,
  );
}

class ActiveRoom {
  const ActiveRoom({required this.callId, required this.kind, required this.seenAt, this.people = 0});

  final String callId;
  final CallKind kind;
  final int seenAt;
  final int people;
}
