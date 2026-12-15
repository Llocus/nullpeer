import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/services/peer_transport.dart';
import 'package:nullpeer/features/settings/widgets/connection_section.dart';

void main() {
  test('the connection report names friends, routes and retries without exposing keys', () {
    final now = DateTime.utc(2026, 12, 15, 22);
    final text = ConnectionSection.report(
      links: [
        const LinkReport(userId: 'friend-1', deviceId: 'abcdef0123456789', route: LinkRoute.direct, rtt: Duration(milliseconds: 42)),
        LinkReport(userId: 'friend-2', deviceId: 'zzzz', route: LinkRoute.failing, failures: 3, retryAt: now.add(const Duration(seconds: 80))),
        const LinkReport(userId: 'me', deviceId: 'phone', route: LinkRoute.server),
      ],
      relayConnected: true,
      nameOf: (id) => id == 'friend-1' ? 'Ana' : 'Bruno',
      ownId: 'me',
      now: now,
    );
    expect(text, contains('server: connected'));
    expect(text, contains('Ana abcdef01 direct 42ms'));
    expect(text, contains('Bruno zzzz failing failures=3 retry in 80s'));
    expect(text, contains('me phone server'));
    expect(text, isNot(contains('abcdef0123456789')));
  });
}
