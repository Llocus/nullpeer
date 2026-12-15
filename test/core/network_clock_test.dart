import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/time/network_clock.dart';

String httpDate(DateTime time) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final utc = time.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${days[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} ${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}

void main() {
  tearDown(NetworkClock.reset);

  test('reads the server date header', () {
    expect(NetworkClock.parseHttpDate('Tue, 15 Dec 2026 20:51:15 GMT'), DateTime.utc(2026, 12, 15, 20, 51, 15));
    expect(NetworkClock.parseHttpDate('yesterday'), isNull);
    expect(NetworkClock.parseHttpDate(null), isNull);
  });

  test('a device whose clock is wrong stamps times on the server clock, whatever its time zone', () {
    final local = DateTime.now();
    final server = local.subtract(const Duration(minutes: 3));
    NetworkClock.observe(httpDate(server), sent: local, received: local.add(const Duration(milliseconds: 80)));
    expect(NetworkClock.now().difference(server).abs(), lessThan(const Duration(seconds: 2)));
    expect(NetworkClock.now().toUtc().difference(server.toUtc()).abs(), lessThan(const Duration(seconds: 2)));
  });

  test('small differences and slow answers leave the clock alone', () {
    final local = DateTime.now();
    NetworkClock.observe(httpDate(local.add(const Duration(milliseconds: 900))), sent: local, received: local);
    expect(NetworkClock.offset, Duration.zero);
    NetworkClock.observe(httpDate(local.add(const Duration(minutes: 5))), sent: local, received: local.add(const Duration(seconds: 8)));
    expect(NetworkClock.offset, Duration.zero);
  });

  test('every api answer keeps the clock in step with the server', () async {
    final server = DateTime.now().add(const Duration(minutes: 10));
    final api = ApiClient('http://server', client: MockClient((_) async => http.Response('{}', 200, headers: {'date': httpDate(server)})));
    await api.request('GET', '/health');
    expect(NetworkClock.offset.inMinutes, closeTo(10, 1));
  });
}
