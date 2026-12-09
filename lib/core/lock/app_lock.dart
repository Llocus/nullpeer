import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../crypto/kdf.dart';
import '../crypto/kdf_platform.dart' as platform;
import '../storage/device_secret_storage.dart';

enum PinResult { ok, wrong, wait }

enum BiometricResult { ok, canceled, failed, unavailable }

abstract interface class LockStorage {
  bool get available;
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class SecureLockStorage implements LockStorage {
  const SecureLockStorage([this._storage = const DeviceSecretStorage()]);

  final FlutterSecureStorage _storage;

  static const _key = 'nullpeer.app_lock';

  @override
  bool get available => !kIsWeb;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

abstract interface class DeviceSecurity {
  Future<bool> biometricsAvailable();
  Future<BiometricResult> authenticate({required String title, required String subtitle, required String cancel});
  Future<void> secureScreen(bool enabled);
}

class NativeDeviceSecurity implements DeviceSecurity {
  const NativeDeviceSecurity();

  static const _channel = MethodChannel('nullpeer/security');

  bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> biometricsAvailable() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('biometricsAvailable') ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<BiometricResult> authenticate({required String title, required String subtitle, required String cancel}) async {
    if (!_supported) return BiometricResult.unavailable;
    try {
      final result = await _channel.invokeMethod<String>('authenticate', {'title': title, 'subtitle': subtitle, 'cancel': cancel});
      return switch (result) {
        'ok' => BiometricResult.ok,
        'canceled' => BiometricResult.canceled,
        'failed' => BiometricResult.failed,
        _ => BiometricResult.unavailable,
      };
    } on PlatformException {
      return BiometricResult.unavailable;
    }
  }

  @override
  Future<void> secureScreen(bool enabled) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('secureScreen', {'enabled': enabled});
    } on PlatformException {
      return;
    }
  }
}

typedef PinDeriver = Future<List<int>> Function(String pin, List<int> salt);

Future<List<int>> derivePin(String pin, List<int> salt) async =>
    (await platform.argon2Derive(password: utf8.encode(pin), salt: salt, memory: 19456, iterations: 2, parallelism: 1)).sublist(0, 32);

abstract final class Pin {
  static const minLength = 4;
  static const maxLength = 8;
  static const freeAttempts = 5;

  static final _pattern = RegExp('^[0-9]{$minLength,$maxLength}\$');

  static bool valid(String pin) => _pattern.hasMatch(pin);

  static bool weak(String pin) {
    if (!valid(pin)) return false;
    if (pin.split('').toSet().length == 1) return true;
    const sequences = '0123456789012345678909876543210987654321';
    return sequences.contains(pin);
  }

  static Duration waitAfter(int failures) {
    if (failures < freeAttempts) return Duration.zero;
    const steps = [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5), Duration(minutes: 15)];
    final index = failures - freeAttempts;
    return index < steps.length ? steps[index] : const Duration(hours: 1);
  }
}

class AppLock extends ChangeNotifier {
  AppLock({LockStorage? storage, DeviceSecurity? device, PinDeriver? derive, DateTime Function()? now})
    : _storage = storage ?? const SecureLockStorage(),
      _device = device ?? const NativeDeviceSecurity(),
      _derive = derive ?? derivePin,
      _now = now ?? DateTime.now;

  final LockStorage _storage;
  final DeviceSecurity _device;
  final PinDeriver _derive;
  final DateTime Function() _now;

  static const delays = [0, 60, 300, 900, 3600];
  static const defaultLength = 6;

  bool Function()? keepUnlocked;

  bool _enabled = false;
  bool _locked = false;
  int _length = defaultLength;
  bool _biometrics = false;
  int _delay = 60;
  bool _hideInRecents = true;
  int _failures = 0;
  int _waitUntil = 0;
  String _salt = '';
  String _hash = '';
  DateTime? _leftAt;

  bool get enabled => _enabled;
  bool get locked => _enabled && _locked;
  bool get available => _storage.available;
  int get length => _length;
  bool get biometrics => _biometrics;
  int get delay => _delay;
  bool get hideInRecents => _hideInRecents;
  int get failures => _failures;

  Duration get remainingWait {
    final left = _waitUntil - _now().millisecondsSinceEpoch;
    return left > 0 ? Duration(milliseconds: left) : Duration.zero;
  }

  Future<void> load() async {
    if (!_storage.available) return;
    try {
      final raw = await _storage.read();
      final json = raw == null ? null : jsonDecode(raw);
      if (json is Map && json['hash'] is String && json['salt'] is String) {
        _hash = json['hash'] as String;
        _salt = json['salt'] as String;
        _length = (json['length'] as num?)?.toInt().clamp(Pin.minLength, Pin.maxLength) ?? defaultLength;
        _biometrics = json['biometrics'] == true;
        _delay = delays.contains(json['delay']) ? json['delay'] as int : 60;
        _hideInRecents = json['hide_in_recents'] != false;
        _failures = (json['failures'] as num?)?.toInt() ?? 0;
        _waitUntil = (json['wait_until'] as num?)?.toInt() ?? 0;
        _enabled = _hash.isNotEmpty;
        _locked = _enabled;
      }
    } on Exception {
      _enabled = false;
    }
    notifyListeners();
    unawaited(_applySecureScreen());
  }

  Future<void> _save() => _storage.write(
    jsonEncode({
      'v': 1,
      'salt': _salt,
      'hash': _hash,
      'length': _length,
      'biometrics': _biometrics,
      'delay': _delay,
      'hide_in_recents': _hideInRecents,
      'failures': _failures,
      'wait_until': _waitUntil,
    }),
  );

  Future<void> _applySecureScreen() => _device.secureScreen(_enabled && _hideInRecents);

  Future<bool> setPin(String pin) async {
    if (!Pin.valid(pin) || !_storage.available) return false;
    final salt = Kdf.randomBytes(16);
    final hash = await _derive(pin, salt);
    final (oldSalt, oldHash, oldLength) = (_salt, _hash, _length);
    _salt = base64Encode(salt);
    _hash = base64Encode(hash);
    _length = pin.length;
    _failures = 0;
    _waitUntil = 0;
    try {
      await _save();
    } on Exception {
      _salt = oldSalt;
      _hash = oldHash;
      _length = oldLength;
      return false;
    }
    _enabled = true;
    _locked = false;
    notifyListeners();
    unawaited(_applySecureScreen());
    return true;
  }

  Future<PinResult> _check(String pin) async {
    if (!_enabled) return PinResult.ok;
    if (remainingWait > Duration.zero) return PinResult.wait;
    _failures++;
    final wait = Pin.waitAfter(_failures);
    _waitUntil = wait == Duration.zero ? 0 : _now().add(wait).millisecondsSinceEpoch;
    await _save();
    final computed = Pin.valid(pin) ? await _derive(pin, base64Decode(_salt)) : const <int>[];
    if (_constantTimeEquals(computed, base64Decode(_hash))) {
      _failures = 0;
      _waitUntil = 0;
      await _save();
      return PinResult.ok;
    }
    notifyListeners();
    return remainingWait > Duration.zero ? PinResult.wait : PinResult.wrong;
  }

  Future<PinResult> unlock(String pin) async {
    final result = await _check(pin);
    if (result == PinResult.ok && _locked) {
      _locked = false;
      notifyListeners();
    }
    return result;
  }

  Future<PinResult> confirm(String pin) => _check(pin);

  Future<PinResult> changePin(String current, String next) async {
    final result = await _check(current);
    if (result != PinResult.ok) return result;
    return await setPin(next) ? PinResult.ok : PinResult.wrong;
  }

  Future<PinResult> disable(String pin) async {
    final result = await _check(pin);
    if (result == PinResult.ok) await reset();
    return result;
  }

  Future<void> reset() async {
    await _storage.delete();
    _enabled = false;
    _locked = false;
    _biometrics = false;
    _failures = 0;
    _waitUntil = 0;
    _salt = '';
    _hash = '';
    notifyListeners();
    unawaited(_applySecureScreen());
  }

  Future<void> _update(void Function() change) async {
    change();
    if (_enabled) await _save();
    notifyListeners();
  }

  Future<void> setBiometrics(bool value) => _update(() => _biometrics = value);

  Future<void> setDelay(int seconds) => _update(() => _delay = delays.contains(seconds) ? seconds : _delay);

  Future<void> setHideInRecents(bool value) async {
    await _update(() => _hideInRecents = value);
    await _applySecureScreen();
  }

  void lock() {
    if (!_enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  void backgrounded() {
    if (!_enabled || (keepUnlocked?.call() ?? false)) return;
    _leftAt ??= _now();
    if (_delay == 0) lock();
  }

  void resumed() {
    final left = _leftAt;
    _leftAt = null;
    if (!_enabled || left == null) return;
    if (_now().difference(left) >= Duration(seconds: _delay)) lock();
  }

  Future<bool> biometricsReady() async => _enabled && _biometrics && await _device.biometricsAvailable();

  Future<bool> biometricsSupported() => _device.biometricsAvailable();

  Future<BiometricResult> verifyBiometrics({required String title, required String subtitle, required String cancel}) =>
      _device.authenticate(title: title, subtitle: subtitle, cancel: cancel);

  Future<BiometricResult> unlockWithBiometrics({required String title, required String subtitle, required String cancel}) async {
    if (!_enabled || !_biometrics) return BiometricResult.unavailable;
    final result = await _device.authenticate(title: title, subtitle: subtitle, cancel: cancel);
    if (result == BiometricResult.ok) {
      _failures = 0;
      _waitUntil = 0;
      await _save();
      _locked = false;
      notifyListeners();
    }
    return result;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length || a.isEmpty) return false;
    var difference = 0;
    for (var index = 0; index < a.length; index++) {
      difference |= a[index] ^ b[index];
    }
    return difference == 0;
  }
}
