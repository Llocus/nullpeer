import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'update_files.dart';
import 'update_models.dart';
import 'update_platform.dart';

const _applicationId = 'com.nullpeer.app';

class IoUpdatePlatform implements UpdatePlatform {
  IoUpdatePlatform({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('nullpeer/updater');

  final MethodChannel _channel;
  File? _pending;

  String get _platform {
    if (Platform.isAndroid) return 'android';
    if (Platform.isLinux) return 'linux';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    return 'ios';
  }

  @override
  bool get canDownload => Platform.isAndroid || Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  Future<String> _arch() async {
    if (Platform.isAndroid) return await _channel.invokeMethod<String>('abi') ?? '';
    return switch (Abi.current()) {
      Abi.linuxX64 || Abi.windowsX64 || Abi.macosX64 => 'x86_64',
      Abi.linuxArm64 || Abi.windowsArm64 || Abi.macosArm64 => 'arm64',
      _ => '',
    };
  }

  Future<Directory> _patchDirectory() async {
    if (Platform.isAndroid) return Directory((await _channel.invokeMethod<String>('patchDirectory'))!);
    final base = Platform.environment['XDG_DATA_HOME'] ?? p.join(Platform.environment['HOME'] ?? '', '.local', 'share');
    return Directory(p.join(base, _applicationId, 'patches'));
  }

  bool get _supportsPatches => Platform.isAndroid || Platform.isLinux;

  @override
  Future<InstalledVersion> installed() async {
    final info = await PackageInfo.fromPlatform();
    final native = int.tryParse(info.buildNumber) ?? 0;
    final build = Platform.isAndroid ? UpdateFiles.splitBuild(native) : native;
    final patch = _supportsPatches ? await UpdateFiles.activePatch(await _patchDirectory(), '${info.version}+$build') : 0;
    return InstalledVersion(platform: _platform, version: info.version, build: build, patch: patch, arch: await _arch());
  }

  Future<File> _target(UpdateOffer offer) async {
    if (offer.isPatch) return File(p.join((await _patchDirectory()).path, 'download.so'));
    final base = Platform.isAndroid ? await getApplicationSupportDirectory() : await getTemporaryDirectory();
    return File(p.join(base.path, 'updates', offer.release.fileName));
  }

  @override
  Future<int> stored(UpdateOffer offer) async {
    if (offer.isPatch && !_supportsPatches) return 0;
    return UpdateFiles.stored(await _target(offer), offer.release);
  }

  @override
  Future<void> install(UpdateOffer offer, Stream<List<int>> bytes, ProgressCallback onProgress, {int offset = 0}) async {
    final release = offer.release;
    if (offer.isPatch) {
      if (!_supportsPatches) throw const UpdateException('ERR_UPDATE_UNSUPPORTED');
      final directory = await _patchDirectory();
      final library = await UpdateFiles.download(bytes, await _target(offer), release, onProgress, offset: offset);
      await UpdateFiles.activatePatch(directory, library, release);
      return;
    }
    final target = await _target(offer);
    await _clearOtherDownloads(target);
    final artifact = await UpdateFiles.download(bytes, target, release, onProgress, offset: offset);
    if (Platform.isAndroid || Platform.isMacOS) {
      _pending = artifact;
      return;
    }
    if (Platform.isLinux) {
      final bundle = Directory(p.dirname(Platform.resolvedExecutable));
      final staged = Directory('${bundle.path}.update');
      try {
        await UpdateFiles.extractBundle(artifact, staged);
        if (!await File(p.join(staged.path, p.basename(Platform.resolvedExecutable))).exists()) {
          throw const UpdateException('ERR_UPDATE_ARCHIVE_INVALID');
        }
        await UpdateFiles.swapBundle(bundle, staged);
      } on FileSystemException {
        throw const UpdateException('ERR_UPDATE_LOCATION_READ_ONLY');
      } finally {
        await artifact.delete();
      }
      final patches = await _patchDirectory();
      if (await patches.exists()) await patches.delete(recursive: true);
      return;
    }
    if (Platform.isWindows) {
      final bundle = Directory(p.dirname(Platform.resolvedExecutable));
      final staged = Directory('${bundle.path}.update');
      try {
        await UpdateFiles.extractBundle(artifact, staged);
        if (!await File(p.join(staged.path, p.basename(Platform.resolvedExecutable))).exists()) {
          throw const UpdateException('ERR_UPDATE_ARCHIVE_INVALID');
        }
        await UpdateFiles.replaceInPlace(staged, bundle);
      } on FileSystemException {
        throw const UpdateException('ERR_UPDATE_LOCATION_READ_ONLY');
      } finally {
        await artifact.delete();
      }
      return;
    }
  }

  Future<void> _clearOtherDownloads(File keep) async {
    final folder = keep.parent;
    if (!await folder.exists()) return;
    await for (final entity in folder.list()) {
      if (entity is File && entity.path != keep.path && entity.path != UpdateFiles.partialOf(keep).path) await entity.delete();
    }
  }

  @override
  Future<InstallMode> installMode(UpdateOffer offer) async {
    if (offer.isPatch || !(Platform.isAndroid || Platform.isMacOS)) return InstallMode.immediate;
    if (Platform.isAndroid && await _channel.invokeMethod<bool>('canInstallSilently') == true) return InstallMode.whenIdle;
    return InstallMode.confirm;
  }

  @override
  Future<void> finishInstall() async {
    final artifact = _pending;
    if (artifact == null || !await artifact.exists()) throw const UpdateException('ERR_UPDATE_DOWNLOAD');
    if (Platform.isMacOS) {
      await Process.start('open', [artifact.path], mode: ProcessStartMode.detached);
      return;
    }
    if (await _channel.invokeMethod<bool>('canInstallPackages') != true) {
      await _channel.invokeMethod<void>('openInstallPermission');
      throw const UpdateException('ERR_UPDATE_PERMISSION_REQUIRED');
    }
    await _channel.invokeMethod<void>('installApk', {'path': artifact.path});
  }

  @override
  Future<void> restart({bool hidden = false}) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('restart');
      return;
    }
    final arguments = [if (hidden) '--hidden'];
    if (Platform.isWindows) {
      await Process.start(Platform.resolvedExecutable, arguments, mode: ProcessStartMode.detached);
    } else {
      await Process.start('/bin/sh', [
        '-c',
        'while kill -0 $pid 2>/dev/null; do sleep 0.2; done; exec "\$0" "\$@"',
        Platform.resolvedExecutable,
        ...arguments,
      ], mode: ProcessStartMode.detached);
    }
    exit(0);
  }

  @override
  Future<bool> isRejected(Release release) async => _supportsPatches && await UpdateFiles.isRejected(await _patchDirectory(), release);

  @override
  Future<void> markHealthy() async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('markHealthy');
      final info = await PackageInfo.fromPlatform();
      final current = '-${info.version}+${UpdateFiles.splitBuild(int.tryParse(info.buildNumber) ?? 0)}-';
      final folder = Directory(p.join((await getApplicationSupportDirectory()).path, 'updates'));
      if (!await folder.exists()) return;
      await for (final entity in folder.list()) {
        if (entity is File && p.basename(entity.path).contains(current)) await entity.delete();
      }
      return;
    }
    if (Platform.isWindows) {
      await UpdateFiles.removeReplaced(Directory(p.dirname(Platform.resolvedExecutable)));
      return;
    }
    if (!Platform.isLinux) return;
    await UpdateFiles.clearBootAttempts(await _patchDirectory());
    final bundle = Directory(p.dirname(Platform.resolvedExecutable));
    await UpdateFiles.restorePrevious(bundle);
    final previous = Directory('${bundle.path}.previous');
    if (await previous.exists()) await previous.delete(recursive: true);
  }
}

UpdatePlatform createPlatform() => IoUpdatePlatform();

Future<void> recoverInstalledData() async {
  if (!Platform.isLinux) return;
  try {
    await UpdateFiles.restorePrevious(Directory(p.dirname(Platform.resolvedExecutable)));
  } on FileSystemException {
    return;
  }
}
