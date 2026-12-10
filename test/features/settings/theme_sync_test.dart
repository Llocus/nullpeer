import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/settings/providers/appearance_provider.dart';
import 'package:nullpeer/features/settings/services/theme_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Device {
  _Device(this.container, this.sync, this.folder);

  final ProviderContainer container;
  final ThemeSync sync;
  final Directory folder;

  AppearanceNotifier get notifier => container.read(appearanceProvider.notifier);
  AppearanceSettings get look => container.read(appearanceProvider);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  final devices = <_Device>[];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('theme_sync');
    devices.clear();
  });

  tearDown(() async {
    for (final device in devices) {
      await device.sync.dispose();
      device.container.dispose();
    }
    await root.delete(recursive: true);
  });

  Future<_Device> device(String name, {String user = 'me'}) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final container = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
    final folder = Directory('${root.path}/$name');
    late _Device self;
    final sync = ThemeSync(
      userId: 'me',
      notifier: container.read(appearanceProvider.notifier),
      photos: ThemePhotos(() async => folder),
      send: (type, body) async {
        for (final other in devices) {
          if (other != self) await other.sync.onFrame(user, type, Map<String, dynamic>.from(body));
        }
        return true;
      },
    );
    self = _Device(container, sync, folder);
    devices.add(self);
    return self;
  }

  test('a theme change on one device reaches the other one', () async {
    final phone = await device('phone');
    final laptop = await device('laptop');
    await phone.notifier.setPalette(AppPalette.light);
    await phone.notifier.setCustomAccent(const Color(0xFF12AB34));
    await phone.notifier.setAudio(AudioSkin.neon);
    await phone.notifier.setMediaSize(MediaSize.huge);
    await phone.notifier.setSpacing(MessageSpacing.compact);
    await pumpEventQueue();
    expect(laptop.look.palette, AppPalette.light);
    expect(laptop.look.accent, const Color(0xFF12AB34));
    expect(laptop.look.audio, AudioSkin.neon);
    expect(laptop.look.mediaSize, MediaSize.huge);
    expect(laptop.look.spacing, MessageSpacing.compact);
  });

  test('the newer theme wins when two devices come online', () async {
    final phone = await device('phone');
    final laptop = await device('laptop');
    await laptop.sync.dispose();
    devices.remove(laptop);
    await phone.notifier.setPalette(AppPalette.mint);
    devices.add(laptop);
    await laptop.sync.announce();
    await pumpEventQueue();
    expect(laptop.look.palette, AppPalette.mint);
    expect(phone.look.palette, AppPalette.mint);
  });

  test('a background photo travels along and lands under its hash', () async {
    final phone = await device('phone');
    final laptop = await device('laptop');
    final bytes = Uint8List.fromList(List.generate(250000, (index) => index % 251));
    final hash = sha256.convert(bytes).toString();
    await phone.folder.create(recursive: true);
    final photo = File('${phone.folder.path}/$hash.jpg')..writeAsBytesSync(bytes);
    await phone.notifier.setChatBackground('file:${photo.path}');
    final received = File('${laptop.folder.path}/$hash.jpg');
    for (var attempt = 0; attempt < 100 && !(received.existsSync() && received.lengthSync() == bytes.length); attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await pumpEventQueue();
    expect(received.existsSync(), isTrue);
    expect(received.readAsBytesSync(), bytes);
    expect(laptop.look.chatBackground, 'file:${received.path}');
  });

  test('frames from other people are ignored', () async {
    final phone = await device('phone');
    final stranger = await device('stranger', user: 'someone-else');
    await stranger.notifier.setPalette(AppPalette.ember);
    await pumpEventQueue();
    expect(phone.look.palette, AppPalette.neon);
  });
}
