import 'dart:convert';
import 'dart:io';

import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/core/platform/network_cost.dart';
import 'package:nullpeer/features/update/update_controller.dart';
import 'package:nullpeer/features/update/update_files.dart';
import 'package:nullpeer/features/update/update_models.dart';
import 'package:nullpeer/features/update/update_platform.dart';
import 'package:nullpeer/features/update/update_service.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

class RecordingPlatform implements UpdatePlatform {
  RecordingPlatform({this.mode = InstallMode.immediate});

  final InstallMode mode;
  var storedBytes = 0;
  var lastOffset = 0;
  final installedBytes = <int>[];
  UpdateOffer? installedOffer;
  var finished = 0;
  UpdateException? finishError;

  @override
  bool get canDownload => true;

  @override
  Future<InstalledVersion> installed() async => const InstalledVersion(platform: 'linux', version: '1.0.0', build: 1, patch: 0, arch: 'x86_64');

  @override
  Future<int> stored(UpdateOffer offer) async => storedBytes;

  @override
  Future<void> install(UpdateOffer offer, Stream<List<int>> bytes, ProgressCallback onProgress, {int offset = 0}) async {
    installedOffer = offer;
    lastOffset = offset;
    await for (final chunk in bytes) {
      installedBytes.addAll(chunk);
    }
  }

  @override
  Future<InstallMode> installMode(UpdateOffer offer) async => offer.isPatch ? InstallMode.immediate : mode;

  @override
  Future<void> finishInstall() async {
    finished++;
    final error = finishError;
    if (error != null) throw error;
  }

  @override
  Future<void> markHealthy() async {}

  @override
  Future<bool> isRejected(Release release) async => false;

  @override
  Future<void> restart({bool hidden = false}) async {}
}

Future<(String, Map<String, dynamic>)> signedRelease(SimpleKeyPair pair, List<int> artifact, {String kind = 'patch', int patch = 1}) async {
  final release = {
    'platform': 'linux',
    'kind': kind,
    'version': '1.0.0',
    'build': 1,
    'patch': patch,
    'arch': 'x86_64',
    'file_name': 'libapp.so',
    'size': artifact.length,
    'sha256': hashing.sha256.convert(artifact).toString(),
    'title': 'Fix',
    'changelog': 'Bugs fixed',
  };
  final message = Release.fromJson({...release, 'signature': ''}).signedMessage;
  release['signature'] = base64Encode((await Ed25519().sign(utf8.encode(message), keyPair: pair)).bytes);
  return (base64Encode((await pair.extractPublicKey()).bytes), release);
}

void main() {
  late Directory temp;

  group('UpdateController', () {
    final artifact = utf8.encode('new bundle');

    Future<ProviderContainer> controller(RecordingPlatform platform, {String kind = 'full'}) async {
      final pair = await Ed25519().newKeyPair();
      final (publicKey, release) = await signedRelease(pair, artifact, kind: kind, patch: kind == 'patch' ? 1 : 0);
      if (kind == 'full') {
        release['version'] = '1.0.1';
        release['build'] = 2;
        release['signature'] = base64Encode(
          (await Ed25519().sign(utf8.encode(Release.fromJson({...release, 'signature': ''}).signedMessage), keyPair: pair)).bytes,
        );
      }
      final client = MockClient((request) async {
        if (request.url.path == '/api/updates/check') {
          return http.Response(
            jsonEncode({'available': true, 'mandatory': false, 'download_url': '/api/updates/download/linux/bundle', 'release': release}),
            200,
          );
        }
        if (request.url.path == '/api/updates/download/linux/bundle') return http.Response.bytes(artifact, 200);
        return http.Response('', 404);
      });
      final container = ProviderContainer(
        overrides: [
          updatePlatformProvider.overrideWithValue(platform),
          updateServiceProvider.overrideWithValue(
            UpdateService(
              api: ApiClient('http://updates.test', client: client),
              publicKey: publicKey,
              platform: platform,
              client: client,
            ),
          ),
        ],
      );
      return container;
    }

    testWidgets('a full release installs by itself where the platform allows it', (tester) async {
      final platform = RecordingPlatform();
      final container = await tester.runAsync(() => controller(platform));
      container!.read(updateControllerProvider);
      await tester.runAsync(() => container.read(updateControllerProvider.notifier).check());
      expect(container.read(updateControllerProvider).phase, UpdatePhase.installed);
      expect(platform.installedBytes, artifact);
      expect(platform.finished, 0);
      container.dispose();
    });

    testWidgets('a full release that needs the system installer is downloaded first and installed on request', (tester) async {
      final platform = RecordingPlatform(mode: InstallMode.confirm)..finishError = const UpdateException('ERR_UPDATE_PERMISSION_REQUIRED');
      final container = await tester.runAsync(() => controller(platform));
      final updates = container!.read(updateControllerProvider.notifier);
      await tester.runAsync(updates.check);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.ready);
      expect(platform.installedBytes, artifact);
      await tester.runAsync(updates.confirmInstall);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.ready);
      expect(container.read(updateControllerProvider).error, 'ERR_UPDATE_PERMISSION_REQUIRED');
      platform.finishError = null;
      await tester.runAsync(updates.confirmInstall);
      expect(platform.finished, 2);
      expect(container.read(updateControllerProvider).error, isNull);
      await tester.runAsync(updates.check);
      expect(platform.installedBytes, artifact);
      container.dispose();
    });

    testWidgets('on mobile data the automatic download waits for Wi-Fi unless the user asks', (tester) async {
      NetworkCost.probe = () async => true;
      addTearDown(() => NetworkCost.probe = () async => false);
      final platform = RecordingPlatform();
      final container = await tester.runAsync(() => controller(platform));
      final updates = container!.read(updateControllerProvider.notifier);
      await tester.runAsync(updates.check);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.available);
      expect(container.read(updateControllerProvider).waitingForWifi, isTrue);
      expect(platform.installedBytes, isEmpty);

      await tester.runAsync(updates.check);
      expect(platform.installedBytes, isEmpty);

      NetworkCost.probe = () async => false;
      await tester.runAsync(() async => updates.resumed());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(container.read(updateControllerProvider).phase, UpdatePhase.installed);
      expect(platform.installedBytes, artifact);
      container.dispose();
    });

    testWidgets('two triggers at the same moment download the release once', (tester) async {
      NetworkCost.probe = () async => true;
      addTearDown(() => NetworkCost.probe = () async => false);
      final platform = RecordingPlatform();
      final container = await tester.runAsync(() => controller(platform));
      final updates = container!.read(updateControllerProvider.notifier);
      await tester.runAsync(updates.check);
      NetworkCost.probe = () async => false;
      await tester.runAsync(() => Future.wait([updates.apply(automatic: true), updates.apply(automatic: true), updates.check()]));
      expect(container.read(updateControllerProvider).phase, UpdatePhase.installed);
      expect(platform.installedBytes, artifact);
      container.dispose();
    });

    testWidgets('the user can still download on mobile data', (tester) async {
      NetworkCost.probe = () async => true;
      addTearDown(() => NetworkCost.probe = () async => false);
      final platform = RecordingPlatform();
      final container = await tester.runAsync(() => controller(platform));
      final updates = container!.read(updateControllerProvider.notifier);
      await tester.runAsync(updates.check);
      await tester.runAsync(updates.apply);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.installed);
      expect(platform.installedBytes, artifact);
      container.dispose();
    });

    testWidgets('a silent Android update waits until the app leaves the screen, then asks if Android held it', (tester) async {
      final platform = RecordingPlatform(mode: InstallMode.whenIdle);
      final container = await tester.runAsync(() => controller(platform));
      final updates = container!.read(updateControllerProvider.notifier);
      await tester.runAsync(updates.check);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.ready);
      expect(platform.finished, 0);
      await tester.runAsync(() async => updates.lifecycleChanged(AppLifecycleState.hidden));
      expect(platform.finished, 1);
      expect(container.read(updateControllerProvider).mode, InstallMode.whenIdle);
      await tester.runAsync(() async => updates.lifecycleChanged(AppLifecycleState.resumed));
      expect(container.read(updateControllerProvider).phase, UpdatePhase.ready);
      expect(container.read(updateControllerProvider).mode, InstallMode.confirm);
      await tester.runAsync(() async => updates.lifecycleChanged(AppLifecycleState.hidden));
      expect(platform.finished, 1);
      container.dispose();
    });

    testWidgets('a patch on a platform with an installer still applies silently', (tester) async {
      final platform = RecordingPlatform(mode: InstallMode.confirm);
      final container = await tester.runAsync(() => controller(platform, kind: 'patch'));
      await tester.runAsync(container!.read(updateControllerProvider.notifier).check);
      expect(container.read(updateControllerProvider).phase, UpdatePhase.installed);
      expect(platform.finished, 0);
      container.dispose();
    });
  });

  setUp(() async => temp = await Directory.systemTemp.createTemp('nullpeer-update'));
  tearDown(() async => temp.delete(recursive: true));

  group('UpdateService', () {
    final artifact = utf8.encode('new compiled code');

    UpdateService service(String publicKey, Map<String, dynamic> response, RecordingPlatform platform) {
      final client = MockClient((request) async {
        if (request.url.path == '/api/updates/check') return http.Response(jsonEncode(response), 200);
        if (request.url.path == '/api/updates/download/linux/libapp.so') return http.Response.bytes(artifact, 200);
        return http.Response('', 404);
      });
      return UpdateService(
        api: ApiClient('http://updates.test', client: client),
        publicKey: publicKey,
        platform: platform,
        client: client,
      );
    }

    test('accepts a correctly signed patch and streams it to the platform', () async {
      final pair = await Ed25519().newKeyPair();
      final (publicKey, release) = await signedRelease(pair, artifact);
      final platform = RecordingPlatform();
      final updates = service(publicKey, {
        'available': true,
        'mandatory': false,
        'download_url': '/api/updates/download/linux/libapp.so',
        'release': release,
      }, platform);
      final offer = await updates.check(await platform.installed());
      expect(offer!.isPatch, isTrue);
      await updates.install(offer, (_, _) {});
      expect(platform.installedBytes, artifact);
    });

    test('rejects tampered metadata, foreign keys and foreign download hosts', () async {
      final pair = await Ed25519().newKeyPair();
      final (publicKey, release) = await signedRelease(pair, artifact);
      final platform = RecordingPlatform();
      final tampered = {...release, 'patch': 2};
      await expectLater(
        service(publicKey, {
          'available': true,
          'download_url': '/api/updates/download/linux/libapp.so',
          'release': tampered,
        }, platform).check(await platform.installed()),
        throwsA(isA<UpdateException>()),
      );
      final other = await Ed25519().newKeyPair();
      final otherKey = base64Encode((await other.extractPublicKey()).bytes);
      await expectLater(
        service(otherKey, {
          'available': true,
          'download_url': '/api/updates/download/linux/libapp.so',
          'release': release,
        }, platform).check(await platform.installed()),
        throwsA(isA<UpdateException>()),
      );
      await expectLater(
        service(publicKey, {
          'available': true,
          'download_url': 'https://evil.example/libapp.so',
          'release': release,
        }, platform).check(await platform.installed()),
        throwsA(isA<UpdateException>()),
      );
    });

    test('returns null when the server has nothing newer', () async {
      final platform = RecordingPlatform();
      expect(await service('', {'available': false}, platform).check(await platform.installed()), isNull);
    });
  });

  group('Resumed downloads', () {
    final artifact = utf8.encode('a long artifact that arrives in two parts');

    test('the service asks only for the missing bytes', () async {
      final pair = await Ed25519().newKeyPair();
      final (publicKey, release) = await signedRelease(pair, artifact);
      final platform = RecordingPlatform()..storedBytes = 10;
      String? range;
      final client = MockClient((request) async {
        if (request.url.path == '/api/updates/check') {
          return http.Response(jsonEncode({'available': true, 'download_url': '/api/updates/download/linux/libapp.so', 'release': release}), 200);
        }
        range = request.headers['Range'];
        return http.Response.bytes(artifact.sublist(10), 206, headers: {'content-range': 'bytes 10-${artifact.length - 1}/${artifact.length}'});
      });
      final updates = UpdateService(
        api: ApiClient('http://updates.test', client: client),
        publicKey: publicKey,
        platform: platform,
        client: client,
      );
      await updates.install((await updates.check(await platform.installed()))!, (_, _) {});
      expect(range, 'bytes=10-');
      expect(platform.lastOffset, 10);
      expect(platform.installedBytes, artifact.sublist(10));
    });

    test('a finished file on disk is used without downloading again', () async {
      final pair = await Ed25519().newKeyPair();
      final (publicKey, release) = await signedRelease(pair, artifact);
      final platform = RecordingPlatform()..storedBytes = artifact.length;
      var downloads = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/api/updates/check') {
          return http.Response(jsonEncode({'available': true, 'download_url': '/api/updates/download/linux/libapp.so', 'release': release}), 200);
        }
        downloads++;
        return http.Response.bytes(artifact, 200);
      });
      final updates = UpdateService(
        api: ApiClient('http://updates.test', client: client),
        publicKey: publicKey,
        platform: platform,
        client: client,
      );
      await updates.install((await updates.check(await platform.installed()))!, (_, _) {});
      expect(downloads, 0);
      expect(platform.lastOffset, artifact.length);
    });

    test('a broken connection keeps the part, and the next download continues it', () async {
      final release = Release.fromJson({
        'platform': 'linux',
        'kind': 'full',
        'version': '1.0.1',
        'build': 2,
        'patch': 0,
        'size': artifact.length,
        'sha256': hashing.sha256.convert(artifact).toString(),
      });
      final target = File(p.join(temp.path, 'updates', 'app.apk'));
      Stream<List<int>> broken() async* {
        yield artifact.sublist(0, 12);
        throw const SocketException('lost');
      }

      await expectLater(UpdateFiles.download(broken(), target, release, (_, _) {}), throwsA(isA<SocketException>()));
      expect(await UpdateFiles.stored(target, release), 12);
      final file = await UpdateFiles.download(Stream.value(artifact.sublist(12)), target, release, (_, _) {}, offset: 12);
      expect(await file.readAsBytes(), artifact);
      expect(await UpdateFiles.stored(target, release), artifact.length);
      expect((await UpdateFiles.download(const Stream.empty(), target, release, (_, _) {}, offset: artifact.length)).path, target.path);
    });
  });

  group('UpdateFiles', () {
    Release release(List<int> bytes, {int patch = 1}) => Release.fromJson({
      'platform': 'linux',
      'kind': 'patch',
      'version': '1.0.0',
      'build': 1,
      'patch': patch,
      'size': bytes.length,
      'sha256': hashing.sha256.convert(bytes).toString(),
    });

    test('downloads verify size and digest', () async {
      final bytes = utf8.encode('payload');
      final target = File(p.join(temp.path, 'out.bin'));
      final progress = <int>[];
      final file = await UpdateFiles.download(Stream.value(bytes), target, release(bytes), (received, _) => progress.add(received));
      expect(await file.readAsBytes(), bytes);
      expect(progress.last, bytes.length);
      await expectLater(UpdateFiles.download(Stream.value(utf8.encode('evilxxx')), target, release(bytes), (_, _) {}), throwsA(isA<UpdateException>()));
      await expectLater(
        UpdateFiles.download(Stream.value(utf8.encode('payload and more')), target, release(bytes), (_, _) {}),
        throwsA(isA<UpdateException>()),
      );
    });

    test('activating a patch writes a manifest the runner understands', () async {
      final patches = Directory(p.join(temp.path, 'patches'))..createSync();
      final bytes = utf8.encode('library');
      final first = await UpdateFiles.download(Stream.value(bytes), File(p.join(patches.path, 'download.so')), release(bytes), (_, _) {});
      File(p.join(patches.path, UpdateFiles.bootAttempts)).writeAsStringSync('1');
      await UpdateFiles.activatePatch(patches, first, release(bytes));
      expect(await UpdateFiles.activePatch(patches, '1.0.0+1'), 1);
      expect(await UpdateFiles.activePatch(patches, '1.0.0+2'), 0);
      expect(File(p.join(patches.path, UpdateFiles.bootAttempts)).existsSync(), isFalse);
      final manifest = PatchManifest.decode(File(p.join(patches.path, UpdateFiles.activeManifest)).readAsStringSync())!;
      expect(manifest.file, 'libapp-1-1.so');
      expect(manifest.sha256, hashing.sha256.convert(bytes).toString());
      final next = utf8.encode('library v2');
      final second = await UpdateFiles.download(Stream.value(next), File(p.join(patches.path, 'download.so')), release(next, patch: 2), (_, _) {});
      await UpdateFiles.activatePatch(patches, second, release(next, patch: 2));
      expect(File(p.join(patches.path, 'libapp-1-1.so')).existsSync(), isFalse);
      expect(await UpdateFiles.activePatch(patches, '1.0.0+1'), 2);
    });

    File tarball(Map<String, List<int>> files) {
      final archive = Archive();
      files.forEach((name, content) => archive.addFile(ArchiveFile.bytes(name, content)..mode = name.endsWith('nullpeer') ? 0x1ed : 0x1a4));
      final file = File(p.join(temp.path, 'bundle.tar.gz'));
      file.writeAsBytesSync(GZipEncoder().encode(TarEncoder().encode(archive)));
      return file;
    }

    test('extracts bundles, strips a single root folder and keeps executables', () async {
      final destination = Directory(p.join(temp.path, 'staged'));
      await UpdateFiles.extractBundle(
        tarball({
          'bundle/nullpeer': [1],
          'bundle/lib/libapp.so': [2],
          'bundle/data/icudtl.dat': [3],
        }),
        destination,
      );
      expect(File(p.join(destination.path, 'nullpeer')).readAsBytesSync(), [1]);
      expect(File(p.join(destination.path, 'lib', 'libapp.so')).existsSync(), isTrue);
      expect(File(p.join(destination.path, 'nullpeer')).statSync().modeString(), startsWith('rwx'));
    });

    test('rejects path traversal in bundles', () async {
      for (final name in ['../escape', 'bundle/../../escape', '/etc/passwd']) {
        await expectLater(
          UpdateFiles.extractBundle(
            tarball({
              name: [1],
            }),
            Directory(p.join(temp.path, 'bad')),
          ),
          throwsA(isA<UpdateException>()),
        );
      }
      expect(File(p.join(temp.path, 'escape')).existsSync(), isFalse);
      expect(UpdateFiles.safeEntryPath('a/./b'), 'a/b');
    });

    test('remembers patches the runner rejected', () async {
      final patches = Directory(p.join(temp.path, 'patches'))..createSync();
      final bytes = utf8.encode('crashy');
      expect(await UpdateFiles.isRejected(patches, release(bytes)), isFalse);
      File(p.join(patches.path, UpdateFiles.rejectedMarker)).writeAsStringSync(release(bytes).sha256);
      expect(await UpdateFiles.isRejected(patches, release(bytes)), isTrue);
      expect(await UpdateFiles.isRejected(patches, release(utf8.encode('fixed'))), isFalse);
    });

    test('swaps bundles atomically and keeps the previous one', () async {
      final current = Directory(p.join(temp.path, 'app'))..createSync();
      File(p.join(current.path, 'version')).writeAsStringSync('old');
      final staged = Directory(p.join(temp.path, 'app.update'))..createSync();
      File(p.join(staged.path, 'version')).writeAsStringSync('new');
      await UpdateFiles.swapBundle(current, staged);
      expect(File(p.join(temp.path, 'app', 'version')).readAsStringSync(), 'new');
      expect(File(p.join(temp.path, 'app.previous', 'version')).readAsStringSync(), 'old');
    });

    test('a Linux update keeps the user data that lives next to the app', () async {
      final current = Directory(p.join(temp.path, 'app'))..createSync();
      File(p.join(current.path, 'nullpeer')).writeAsStringSync('old');
      Directory(p.join(current.path, 'lib')).createSync();
      File(p.join(current.path, 'device-secrets.json')).writeAsStringSync('keys');
      Directory(p.join(current.path, 'history')).createSync();
      File(p.join(current.path, 'history', 'chat.bin')).writeAsStringSync('messages');
      final staged = Directory(p.join(temp.path, 'app.update'))..createSync();
      File(p.join(staged.path, 'nullpeer')).writeAsStringSync('new');
      Directory(p.join(staged.path, 'lib')).createSync();
      await UpdateFiles.swapBundle(current, staged);
      expect(File(p.join(current.path, 'nullpeer')).readAsStringSync(), 'new');
      expect(File(p.join(current.path, 'device-secrets.json')).readAsStringSync(), 'keys');
      expect(File(p.join(current.path, 'history', 'chat.bin')).readAsStringSync(), 'messages');
      expect(staged.existsSync(), isFalse);
      expect(Directory(p.join(temp.path, 'app.previous')).listSync().map((entity) => p.basename(entity.path)).toSet(), {'nullpeer', 'lib'});
    });

    test('brings back the data an older version moved aside with the whole folder', () async {
      final current = Directory(p.join(temp.path, 'app'))..createSync();
      File(p.join(current.path, 'nullpeer')).writeAsStringSync('new');
      File(p.join(current.path, 'shared_preferences.json')).writeAsStringSync('fresh');
      final previous = Directory(p.join(temp.path, 'app.previous'))..createSync();
      File(p.join(previous.path, 'nullpeer')).writeAsStringSync('old');
      File(p.join(previous.path, 'shared_preferences.json')).writeAsStringSync('stale');
      File(p.join(previous.path, 'device-secrets.json')).writeAsStringSync('keys');
      Directory(p.join(previous.path, 'blobs', 'user')).createSync(recursive: true);
      File(p.join(previous.path, 'blobs', 'user', 'photo')).writeAsStringSync('jpeg');
      Directory(p.join(previous.path, 'history')).createSync();
      File(p.join(previous.path, 'history', 'old-chat.bin')).writeAsStringSync('old chat');
      File(p.join(previous.path, 'history', 'busy-chat.bin')).writeAsStringSync('stale');
      Directory(p.join(current.path, 'history')).createSync();
      File(p.join(current.path, 'history', 'busy-chat.bin')).writeAsStringSync('latest');
      expect(await UpdateFiles.restorePrevious(current), 3);
      expect(File(p.join(current.path, 'history', 'old-chat.bin')).readAsStringSync(), 'old chat');
      expect(File(p.join(current.path, 'history', 'busy-chat.bin')).readAsStringSync(), 'latest');
      expect(File(p.join(current.path, 'nullpeer')).readAsStringSync(), 'new');
      expect(File(p.join(current.path, 'shared_preferences.json')).readAsStringSync(), 'fresh');
      expect(File(p.join(current.path, 'device-secrets.json')).readAsStringSync(), 'keys');
      expect(File(p.join(current.path, 'blobs', 'user', 'photo')).readAsStringSync(), 'jpeg');
      expect(await UpdateFiles.restorePrevious(current), 0);
    });

    test('a later update does not throw away data still waiting to come back', () async {
      final current = Directory(p.join(temp.path, 'app'))..createSync();
      File(p.join(current.path, 'nullpeer')).writeAsStringSync('v2');
      final previous = Directory(p.join(temp.path, 'app.previous'))..createSync();
      File(p.join(previous.path, 'device-secrets.json')).writeAsStringSync('keys');
      final staged = Directory(p.join(temp.path, 'app.update'))..createSync();
      File(p.join(staged.path, 'nullpeer')).writeAsStringSync('v3');
      await UpdateFiles.swapBundle(current, staged);
      expect(File(p.join(current.path, 'nullpeer')).readAsStringSync(), 'v3');
      expect(File(p.join(current.path, 'device-secrets.json')).readAsStringSync(), 'keys');
    });
  });

  group('Windows bundle', () {
    late Directory root;

    setUp(() async => root = await Directory.systemTemp.createTemp('bundle'));
    tearDown(() async => root.delete(recursive: true));

    Future<File> zip(Map<String, String> files) async {
      final archive = Archive();
      for (final entry in files.entries) {
        archive.addFile(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
      }
      return File('${root.path}/update.zip').writeAsBytes(ZipEncoder().encode(archive));
    }

    test('a zip replaces the files of the running bundle and keeps the old ones until the next start', () async {
      final bundle = await Directory('${root.path}/app').create();
      await File('${bundle.path}/nullpeer.exe').writeAsString('old exe');
      await Directory('${bundle.path}/data').create();
      await File('${bundle.path}/data/app.so').writeAsString('old so');
      await File('${bundle.path}/keep.txt').writeAsString('untouched');
      final staged = Directory('${root.path}/app.update');
      await UpdateFiles.extractBundle(await zip({'nullpeer.exe': 'new exe', 'data/app.so': 'new so', 'data/extra.dll': 'added'}), staged);
      await UpdateFiles.replaceInPlace(staged, bundle);
      expect(await File('${bundle.path}/nullpeer.exe').readAsString(), 'new exe');
      expect(await File('${bundle.path}/data/app.so').readAsString(), 'new so');
      expect(await File('${bundle.path}/data/extra.dll').readAsString(), 'added');
      expect(await File('${bundle.path}/keep.txt').readAsString(), 'untouched');
      expect(await File('${bundle.path}/nullpeer.exe.old').readAsString(), 'old exe');
      expect(await staged.exists(), isFalse);
      await UpdateFiles.removeReplaced(bundle);
      expect(await File('${bundle.path}/nullpeer.exe.old').exists(), isFalse);
      expect(await File('${bundle.path}/data/app.so.old').exists(), isFalse);
    });

    test('a zip that climbs out of the folder is refused', () async {
      await expectLater(UpdateFiles.extractBundle(await zip({'../evil.exe': 'x'}), Directory('${root.path}/staged')), throwsA(isA<UpdateException>()));
    });
  });

  test('a split apk build code maps back to the release build', () {
    expect(UpdateFiles.splitBuild(2004), 4);
    expect(UpdateFiles.splitBuild(1008), 8);
    expect(UpdateFiles.splitBuild(4008), 8);
    expect(UpdateFiles.splitBuild(8), 8);
  });

  test('the Android patch loader checks patches against the same release build the app writes', () {
    final loader = File('android/app/src/main/kotlin/com/nullpeer/app/PatchLoader.kt').readAsStringSync();
    expect(loader, contains('to releaseBuild(code)'));
    expect(loader, contains('fun releaseBuild(code: Long): Long = if (code >= 1000) code % 1000 else code'));
    expect(loader, contains('manifest["version"] == "\$version+\$build"'));
  });
}
