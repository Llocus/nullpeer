import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'keyring_probe.dart';

class DeviceSecretStorage extends FlutterSecureStorage {
  const DeviceSecretStorage();

  static bool _keyringMissing = false;
  static bool? _ready;
  static Map<String, String>? _secrets;
  static Future<void> _writing = Future.value();
  static Future<void> _keyringQueue = Future.value();

  @visibleForTesting
  static bool Function() keyringRewritesWholeFile = () => !kIsWeb && Platform.isWindows;

  @visibleForTesting
  static Future<bool> Function() keyringReady = systemKeyringReady;

  @visibleForTesting
  static Future<File> Function() fileLocation = () async => File(p.join((await getApplicationSupportDirectory()).path, 'device-secrets.json'));

  static bool get usesFile => _keyringMissing;

  @visibleForTesting
  static void reset() {
    _keyringMissing = false;
    _ready = null;
    _secrets = null;
    _writing = Future.value();
    _keyringQueue = Future.value();
  }

  static Future<T> _oneAtATime<T>(Future<T> Function() action) {
    final result = _keyringQueue.then((_) => action());
    _keyringQueue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static bool missingKeyring(PlatformException error) {
    if (kIsWeb || !Platform.isLinux || error.code == 'KeyringLocked') return false;
    final message = '${error.message} ${error.details ?? ''}';
    return message.contains('ServiceUnknown') ||
        message.contains('org.freedesktop.secrets was not provided') ||
        message.contains('Cannot autolaunch D-Bus') ||
        message.contains('/org/freedesktop/secrets/aliases/default');
  }

  static Future<Map<String, String>> _load() async {
    final cached = _secrets;
    if (cached != null) return cached;
    final file = await fileLocation();
    var loaded = <String, String>{};
    if (file.existsSync()) {
      try {
        loaded = (jsonDecode(await file.readAsString()) as Map).cast<String, String>();
      } on FormatException {
        loaded = <String, String>{};
      }
    }
    return _secrets = loaded;
  }

  static Future<void> _save(Map<String, String> secrets) => _writing = _writing.then((_) async {
    final file = await fileLocation();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(secrets), flush: true);
    await Process.run('chmod', ['600', temporary.path]);
    await temporary.rename(file.path);
  });

  static Future<bool> _decide() async {
    if (kIsWeb || !Platform.isLinux || FlutterSecureStoragePlatform.instance is! MethodChannelFlutterSecureStorage) return true;
    final file = await fileLocation();
    if (file.existsSync() && (await _load()).isNotEmpty) return false;
    return keyringReady();
  }

  Future<T> _guard<T>(Future<T> Function() keyring, Future<T> Function(Map<String, String> secrets) local) async {
    if (!_keyringMissing && _ready == null) {
      final ready = await _decide();
      _ready = ready;
      if (!ready) _keyringMissing = true;
    }
    if (_keyringMissing) return local(await _load());
    try {
      return await (keyringRewritesWholeFile() ? _oneAtATime(keyring) : keyring());
    } on PlatformException catch (error) {
      if (!missingKeyring(error)) rethrow;
      _keyringMissing = true;
      return local(await _load());
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _guard(
    () => super.read(key: key, iOptions: iOptions, aOptions: aOptions, lOptions: lOptions, webOptions: webOptions, mOptions: mOptions, wOptions: wOptions),
    (secrets) async => secrets[key],
  );

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _guard(
    () => super.write(
      key: key,
      value: value,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    ),
    (secrets) {
      if (value == null) {
        secrets.remove(key);
      } else {
        secrets[key] = value;
      }
      return _save(secrets);
    },
  );

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _guard(
    () => super.delete(key: key, iOptions: iOptions, aOptions: aOptions, lOptions: lOptions, webOptions: webOptions, mOptions: mOptions, wOptions: wOptions),
    (secrets) => secrets.remove(key) == null ? Future.value() : _save(secrets),
  );
}
