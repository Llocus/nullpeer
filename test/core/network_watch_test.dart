import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/realtime/network_watch_io.dart';

void main() {
  test('a change in the network addresses is reported once', () async {
    final answers = ['wlan0=192.168.0.2', 'wlan0=192.168.0.2', 'rmnet0=10.0.0.5', 'rmnet0=10.0.0.5'];
    var index = 0;
    final changes = await networkChanges(
      every: const Duration(milliseconds: 10),
      fingerprint: () async => answers[index < answers.length - 1 ? index++ : index],
    ).take(1).toList().timeout(const Duration(seconds: 2));
    expect(changes, hasLength(1));
  });

  test('a cancelled watch stops checking the network', () async {
    var checks = 0;
    Future<String> fingerprint() async {
      checks++;
      return 'same';
    }

    for (var round = 0; round < 3; round++) {
      final watch = networkChanges(every: const Duration(milliseconds: 5), fingerprint: fingerprint).listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await watch.cancel();
    }
    expect(checks, greaterThan(3));
    checks = 0;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(checks, 0);
  });
}
