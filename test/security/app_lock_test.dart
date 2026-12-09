import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/lock/app_lock.dart';

class MemoryLockStorage implements LockStorage {
  String? _value;

  String? get value => _value;

  @override
  bool get available => true;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;

  @override
  Future<void> delete() async => _value = null;
}

class FakeDeviceSecurity implements DeviceSecurity {
  bool _available = false;
  BiometricResult _result = BiometricResult.ok;
  bool secureScreenEnabled = false;

  set available(bool v) => _available = v;
  set result(BiometricResult v) => _result = v;

  @override
  Future<bool> biometricsAvailable() async => _available;

  @override
  Future<BiometricResult> authenticate({required String title, required String subtitle, required String cancel}) async => _result;

  @override
  Future<void> secureScreen(bool enabled) async => secureScreenEnabled = enabled;
}

Future<List<int>> fakeDerive(String pin, List<int> salt) async {
  final bytes = utf8.encode(pin);
  return List<int>.generate(32, (i) => bytes[i % bytes.length] ^ salt[i % salt.length]);
}

void main() {
  late MemoryLockStorage storage;
  late FakeDeviceSecurity device;
  late AppLock lock;
  late DateTime now;

  setUp(() {
    storage = MemoryLockStorage();
    device = FakeDeviceSecurity();
    now = DateTime(2026, 1, 1);
    lock = AppLock(storage: storage, device: device, derive: fakeDerive, now: () => now);
  });

  group('Pin.waitAfter', () {
    test('no wait for first 5 failures', () {
      expect(Pin.waitAfter(0), Duration.zero);
      expect(Pin.waitAfter(1), Duration.zero);
      expect(Pin.waitAfter(2), Duration.zero);
      expect(Pin.waitAfter(3), Duration.zero);
      expect(Pin.waitAfter(4), Duration.zero);
    });

    test('escalating waits after 5 failures', () {
      expect(Pin.waitAfter(5), const Duration(seconds: 30));
      expect(Pin.waitAfter(6), const Duration(minutes: 1));
      expect(Pin.waitAfter(7), const Duration(minutes: 2));
      expect(Pin.waitAfter(8), const Duration(minutes: 5));
      expect(Pin.waitAfter(9), const Duration(minutes: 15));
    });

    test('caps at 1 hour', () {
      expect(Pin.waitAfter(10), const Duration(hours: 1));
      expect(Pin.waitAfter(20), const Duration(hours: 1));
    });
  });

  group('Pin.valid', () {
    test('accepts 4-8 digit PINs', () {
      expect(Pin.valid('1234'), isTrue);
      expect(Pin.valid('12345678'), isTrue);
    });

    test('rejects too short, too long, or non-digit', () {
      expect(Pin.valid('123'), isFalse);
      expect(Pin.valid('123456789'), isFalse);
      expect(Pin.valid('abcd'), isFalse);
      expect(Pin.valid('12a4'), isFalse);
    });
  });

  group('Pin.weak', () {
    test('detects repeated digits', () {
      expect(Pin.weak('1111'), isTrue);
      expect(Pin.weak('9999'), isTrue);
    });

    test('detects sequential digits', () {
      expect(Pin.weak('1234'), isTrue);
      expect(Pin.weak('4321'), isTrue);
      expect(Pin.weak('12345678'), isTrue);
    });

    test('accepts non-sequential PINs', () {
      expect(Pin.weak('1357'), isFalse);
      expect(Pin.weak('2468'), isFalse);
    });
  });

  group('setPin', () {
    test('stores hash and salt', () async {
      await lock.setPin('1234');
      expect(lock.enabled, isTrue);
      expect(storage.value, isNotNull);
      final json = jsonDecode(storage.value!) as Map<String, dynamic>;
      expect(json['hash'], isNotEmpty);
      expect(json['salt'], isNotEmpty);
      expect(json['length'], 4);
    });

    test('rejects invalid PIN', () async {
      expect(await lock.setPin('123'), isFalse);
      expect(await lock.setPin('abcd'), isFalse);
      expect(lock.enabled, isFalse);
    });
  });

  group('unlock', () {
    test('correct PIN unlocks', () async {
      await lock.setPin('1234');
      lock.lock();
      expect(lock.locked, isTrue);
      expect(await lock.unlock('1234'), PinResult.ok);
      expect(lock.locked, isFalse);
    });

    test('wrong PIN returns wrong', () async {
      await lock.setPin('1234');
      lock.lock();
      expect(await lock.unlock('5678'), PinResult.wrong);
      expect(lock.locked, isTrue);
    });

    test('wrong PIN increments failures', () async {
      await lock.setPin('1234');
      lock.lock();
      await lock.unlock('5678');
      expect(lock.failures, 1);
      await lock.unlock('5678');
      expect(lock.failures, 2);
    });

    test('returns wait after 5 failures', () async {
      await lock.setPin('1234');
      lock.lock();
      for (var i = 0; i < 5; i++) {
        await lock.unlock('0000');
      }
      expect(lock.failures, 5);
      expect(await lock.unlock('1234'), PinResult.wait);
    });

    test('remainingWait reflects the delay', () async {
      await lock.setPin('1234');
      lock.lock();
      for (var i = 0; i < 5; i++) {
        await lock.unlock('0000');
      }
      expect(lock.remainingWait, const Duration(seconds: 30));
    });
  });

  group('changePin', () {
    test('changes PIN after correct current', () async {
      await lock.setPin('1234');
      expect(await lock.changePin('1234', '5678'), PinResult.ok);
      lock.lock();
      expect(await lock.unlock('5678'), PinResult.ok);
    });

    test('rejects wrong current PIN', () async {
      await lock.setPin('1234');
      expect(await lock.changePin('9999', '5678'), PinResult.wrong);
      lock.lock();
      expect(await lock.unlock('1234'), PinResult.ok);
    });
  });

  group('disable', () {
    test('disables lock with correct PIN', () async {
      await lock.setPin('1234');
      expect(await lock.disable('1234'), PinResult.ok);
      expect(lock.enabled, isFalse);
    });

    test('keeps lock with wrong PIN', () async {
      await lock.setPin('1234');
      expect(await lock.disable('9999'), PinResult.wrong);
      expect(lock.enabled, isTrue);
    });
  });

  group('backgrounded/resumed', () {
    test('locks immediately with zero delay', () async {
      await lock.setPin('1234');
      await lock.setDelay(0);
      lock.backgrounded();
      expect(lock.locked, isTrue);
    });

    test('locks after delay elapses', () async {
      await lock.setPin('1234');
      await lock.setDelay(60);
      lock.backgrounded();
      expect(lock.locked, isFalse);
      now = now.add(const Duration(seconds: 61));
      lock.resumed();
      expect(lock.locked, isTrue);
    });

    test('does not lock if resumed before delay', () async {
      await lock.setPin('1234');
      await lock.setDelay(60);
      lock.backgrounded();
      now = now.add(const Duration(seconds: 30));
      lock.resumed();
      expect(lock.locked, isFalse);
    });
  });

  group('biometrics', () {
    test('unlockWithBiometrics clears lock on success', () async {
      await lock.setPin('1234');
      await lock.setBiometrics(true);
      device._available = true;
      device._result = BiometricResult.ok;
      lock.lock();
      expect(await lock.unlockWithBiometrics(title: 't', subtitle: 's', cancel: 'c'), BiometricResult.ok);
      expect(lock.locked, isFalse);
    });

    test('unlockWithBiometrics unavailable when not enabled', () async {
      await lock.setPin('1234');
      expect(await lock.unlockWithBiometrics(title: 't', subtitle: 's', cancel: 'c'), BiometricResult.unavailable);
    });
  });

  group('load', () {
    test('restores state from storage', () async {
      await lock.setPin('1234');
      await lock.setBiometrics(true);
      await lock.setDelay(300);
      final lock2 = AppLock(storage: storage, device: device, derive: fakeDerive, now: () => now);
      await lock2.load();
      expect(lock2.enabled, isTrue);
      expect(lock2.biometrics, isTrue);
      expect(lock2.delay, 300);
      expect(lock2.length, 4);
    });
  });
}
