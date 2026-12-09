import 'dart:convert';
import 'dart:io';

import 'package:nullpeer/core/storage/device_secret_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Map<String, String> keyring;
  late PlatformException? failure;
  late int keyringCalls;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('secrets');
    keyring = {};
    failure = null;
    keyringCalls = 0;
    DeviceSecretStorage.reset();
    DeviceSecretStorage.keyringReady = () async => true;
    DeviceSecretStorage.keyringRewritesWholeFile = () => false;
    DeviceSecretStorage.fileLocation = () async => File('${folder.path}/device-secrets.json');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      keyringCalls++;
      final error = failure;
      if (error != null) throw error;
      final arguments = (call.arguments as Map).cast<String, Object?>();
      final key = arguments['key'] as String?;
      return switch (call.method) {
        'read' => keyring[key],
        'write' => keyring[key!] = arguments['value']! as String,
        'delete' => keyring.remove(key),
        _ => null,
      };
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await folder.delete(recursive: true);
  });

  test('the system key store is used when it exists', () async {
    const storage = DeviceSecretStorage();
    await storage.write(key: 'a', value: '1');
    expect(await storage.read(key: 'a'), '1');
    expect(keyring, {'a': '1'});
    expect(File('${folder.path}/device-secrets.json').existsSync(), isFalse);
    expect(DeviceSecretStorage.usesFile, isFalse);
  });

  test('without a key store on Linux the secrets go to a file only this user can read', () async {
    failure = PlatformException(
      code: 'Libsecret error',
      message: 'GDBus.Error:org.freedesktop.DBus.Error.ServiceUnknown: The name org.freedesktop.secrets was not provided by any .service files',
    );
    const storage = DeviceSecretStorage();
    expect(await storage.read(key: 'session'), isNull);
    await storage.write(key: 'session', value: 'token');
    await storage.write(key: 'other', value: 'x');
    await storage.delete(key: 'other');
    expect(await storage.read(key: 'session'), 'token');
    expect(DeviceSecretStorage.usesFile, isTrue);
    expect(keyringCalls, 1);
    final file = File('${folder.path}/device-secrets.json');
    expect(jsonDecode(file.readAsStringSync()), {'session': 'token'});
    expect((await file.stat()).modeString(), 'rw-------');
    DeviceSecretStorage.reset();
    DeviceSecretStorage.fileLocation = () async => file;
    expect(await const DeviceSecretStorage().read(key: 'session'), 'token');
  }, testOn: 'linux');

  test('a key store with no wallet, after the person declines creating one, also uses the file', () async {
    failure = PlatformException(
      code: 'Libsecret error',
      message: "secret_password_storev_sync: No such object path '/org/freedesktop/secrets/aliases/default'",
    );
    await const DeviceSecretStorage().write(key: 'k', value: 'v');
    expect(DeviceSecretStorage.usesFile, isTrue);
    expect(await const DeviceSecretStorage().read(key: 'k'), 'v');
  }, testOn: 'linux');

  test('without a ready key store the file is used at once, so no key store wizard opens', () async {
    DeviceSecretStorage.keyringReady = () async => false;
    await const DeviceSecretStorage().write(key: 'k', value: 'v');
    expect(await const DeviceSecretStorage().read(key: 'k'), 'v');
    expect((keyringCalls, DeviceSecretStorage.usesFile), (0, true));
  }, testOn: 'linux');

  test('once secrets live in the file they stay there even if a key store shows up later', () async {
    File('${folder.path}/device-secrets.json').writeAsStringSync('{"k":"from file"}');
    expect(await const DeviceSecretStorage().read(key: 'k'), 'from file');
    expect(keyringCalls, 0);
  }, testOn: 'linux');

  test('a locked key store is never replaced by the file', () async {
    failure = PlatformException(code: 'KeyringLocked', message: 'KeyringLocked');
    await expectLater(const DeviceSecretStorage().read(key: 'history'), throwsA(isA<PlatformException>()));
    expect(DeviceSecretStorage.usesFile, isFalse);
    expect(File('${folder.path}/device-secrets.json').existsSync(), isFalse);
  });

  test('other key store errors are not hidden', () async {
    failure = PlatformException(code: 'Libsecret error', message: 'Prompt dismissed');
    await expectLater(const DeviceSecretStorage().write(key: 'k', value: 'v'), throwsA(isA<PlatformException>()));
    expect(DeviceSecretStorage.usesFile, isFalse);
  });

  test('a key store that rewrites one whole file gets one change at a time, so parallel writes all survive', () async {
    DeviceSecretStorage.keyringRewritesWholeFile = () => true;
    var saved = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = (call.arguments as Map).cast<String, Object?>();
      final key = arguments['key'] as String?;
      final loaded = Map.of(saved);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      switch (call.method) {
        case 'write':
          loaded[key!] = arguments['value']! as String;
        case 'delete':
          loaded.remove(key);
        case 'read':
          return loaded[key];
      }
      saved = loaded;
      return null;
    });
    const storage = DeviceSecretStorage();
    await Future.wait([for (var i = 0; i < 6; i++) storage.write(key: 'k$i', value: '$i')]);
    expect(saved, {for (var i = 0; i < 6; i++) 'k$i': '$i'});
    expect(await storage.read(key: 'k3'), '3');
  });
}
