import 'dart:convert';

import 'package:nullpeer/core/lock/app_lock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryLockStorage implements LockStorage {
  String? value;
  bool fail = false;

  @override
  bool get available => true;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String next) async {
    if (fail) throw Exception('vault refused');
    value = next;
  }

  @override
  Future<void> delete() async => value = null;
}

class FakeDevice implements DeviceSecurity {
  bool biometrics = true;
  BiometricResult answer = BiometricResult.ok;
  final secure = <bool>[];

  @override
  Future<BiometricResult> authenticate({required String title, required String subtitle, required String cancel}) async => answer;

  @override
  Future<bool> biometricsAvailable() async => biometrics;

  @override
  Future<void> secureScreen(bool enabled) async => secure.add(enabled);
}

Future<List<int>> fastDerive(String pin, List<int> salt) async => sha256.convert([...utf8.encode(pin), ...salt]).bytes;

void main() {
  late MemoryLockStorage storage;
  late FakeDevice device;
  late DateTime clock;

  AppLock build() => AppLock(storage: storage, device: device, derive: fastDerive, now: () => clock);

  setUp(() {
    storage = MemoryLockStorage();
    device = FakeDevice();
    clock = DateTime(2026, 1, 1);
  });

  test('PIN rules reject short, long, non-numeric and easy PINs', () {
    expect(Pin.valid('1234'), isTrue);
    expect(Pin.valid('123'), isFalse);
    expect(Pin.valid('123456789'), isFalse);
    expect(Pin.valid('12a4'), isFalse);
    expect(Pin.weak('0000'), isTrue);
    expect(Pin.weak('654321'), isTrue);
    expect(Pin.weak('2580'), isFalse);
    expect(Pin.waitAfter(4), Duration.zero);
    expect(Pin.waitAfter(5), const Duration(seconds: 30));
    expect(Pin.waitAfter(50), const Duration(hours: 1));
  });

  test('the PIN is stored only as a salted hash and locks the next launch', () async {
    final lock = build();
    await lock.load();
    expect(lock.enabled, isFalse);
    expect(await lock.setPin('2580'), isTrue);
    expect(lock.locked, isFalse);
    expect(storage.value, isNot(contains('2580')));
    expect(device.secure.last, isTrue);

    final relaunched = build();
    await relaunched.load();
    expect(relaunched.locked, isTrue);
    expect(relaunched.length, 4);
    expect(await relaunched.unlock('1111'), PinResult.wrong);
    expect(relaunched.locked, isTrue);
    expect(await relaunched.unlock('2580'), PinResult.ok);
    expect(relaunched.locked, isFalse);
    expect(relaunched.failures, 0);
  });

  test('failures are saved before checking and force a growing wait', () async {
    final lock = build();
    await lock.setPin('2580');
    lock.lock();
    for (var attempt = 0; attempt < 4; attempt++) {
      expect(await lock.unlock('1111'), PinResult.wrong);
    }
    expect(await lock.unlock('1111'), PinResult.wait);
    expect(await lock.unlock('2580'), PinResult.wait);
    expect(lock.locked, isTrue);

    final restarted = build();
    await restarted.load();
    expect(restarted.failures, 5);
    expect(restarted.remainingWait, const Duration(seconds: 30));
    clock = clock.add(const Duration(seconds: 31));
    expect(await restarted.unlock('2580'), PinResult.ok);
  });

  test('locking follows the chosen delay after leaving the app', () async {
    final lock = build();
    await lock.setPin('2580');
    lock.backgrounded();
    clock = clock.add(const Duration(seconds: 30));
    lock.resumed();
    expect(lock.locked, isFalse);
    lock.backgrounded();
    clock = clock.add(const Duration(seconds: 61));
    lock.resumed();
    expect(lock.locked, isTrue);

    await lock.unlock('2580');
    await lock.setDelay(0);
    lock.backgrounded();
    expect(lock.locked, isTrue);

    await lock.unlock('2580');
    lock.keepUnlocked = () => true;
    lock.backgrounded();
    expect(lock.locked, isFalse);
  });

  test('changing and disabling need the current PIN', () async {
    final lock = build();
    await lock.setPin('2580');
    expect(await lock.changePin('1111', '3691'), PinResult.wrong);
    expect(await lock.changePin('2580', '3691'), PinResult.ok);
    expect(await lock.disable('2580'), PinResult.wrong);
    expect(await lock.disable('3691'), PinResult.ok);
    expect(lock.enabled, isFalse);
    expect(storage.value, isNull);
    expect(device.secure.last, isFalse);
  });

  test('biometrics unlock only when enabled and confirmed by the device', () async {
    final lock = build();
    await lock.setPin('2580');
    lock.lock();
    expect(await lock.unlockWithBiometrics(title: '', subtitle: '', cancel: ''), BiometricResult.unavailable);
    await lock.setBiometrics(true);
    device.answer = BiometricResult.failed;
    expect(await lock.unlockWithBiometrics(title: '', subtitle: '', cancel: ''), BiometricResult.failed);
    expect(lock.locked, isTrue);
    device.answer = BiometricResult.ok;
    expect(await lock.unlockWithBiometrics(title: '', subtitle: '', cancel: ''), BiometricResult.ok);
    expect(lock.locked, isFalse);
  });

  test('a vault that refuses to save keeps the lock off', () async {
    storage.fail = true;
    final lock = build();
    expect(await lock.setPin('2580'), isFalse);
    expect(lock.enabled, isFalse);
  });
}
