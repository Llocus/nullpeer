import 'package:nullpeer/features/activities/games/activity_rules.dart';
import 'package:nullpeer/features/activities/services/activity_service.dart';
import 'package:nullpeer/features/servers/widgets/voice_room.dart';
import 'package:flutter_test/flutter_test.dart';

ActivitySession session(ActivityStatus status) => ActivitySession(
  id: 'act_0123456789abcdef01234567',
  type: ActivityType.chess,
  host: 'me',
  conversation: 'srv:s:c',
  state: null,
  updatedAt: 0,
  status: status,
);

void main() {
  test('a room activity counts as running only while someone can still play it', () {
    expect(roomActivityRunning(null, mine: true), isFalse);
    expect(roomActivityRunning(null, mine: false), isTrue);
    expect(roomActivityRunning(session(ActivityStatus.active), mine: true), isTrue);
    expect(roomActivityRunning(session(ActivityStatus.joining), mine: false), isTrue);
    expect(roomActivityRunning(session(ActivityStatus.ended), mine: false), isFalse);
  });
}
