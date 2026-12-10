import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'update_models.dart';
import 'update_platform.dart';

class PatchManifest {
  const PatchManifest({required this.version, required this.file, required this.sha256, required this.patch});

  final String version;
  final String file;
  final String sha256;
  final int patch;

  String encode() => 'version=$version\nfile=$file\nsha256=$sha256\npatch=$patch\n';

  static PatchManifest? decode(String raw) {
    final values = <String, String>{};
    for (final line in raw.split('\n')) {
      final index = line.indexOf('=');
      if (index > 0) values[line.substring(0, index).trim()] = line.substring(index + 1).trim();
    }
    final version = values['version'];
    final file = values['file'];
    final sha256 = values['sha256'];
    final patch = int.tryParse(values['patch'] ?? '');
    if (version == null || file == null || sha256 == null || patch == null) return null;
    return PatchManifest(version: version, file: file, sha256: sha256, patch: patch);
  }
}

class UpdateFiles {
  static int splitBuild(int build) => build >= 1000 ? build % 1000 : build;

  const UpdateFiles._();

  static const activeManifest = 'active';
  static const bootAttempts = 'boot_attempts';
  static const rejectedMarker = 'rejected';

  static Future<bool> isRejected(Directory patches, Release release) async {
    final marker = File(p.join(patches.path, rejectedMarker));
    return await marker.exists() && (await marker.readAsString()).trim() == release.sha256;
  }

  static File partialOf(File target) => File('${target.path}.part');

  static Future<int> stored(File target, Release release) async {
    if (await target.exists() && await target.length() == release.size && await _digestOf(target) == release.sha256) return release.size;
    final partial = partialOf(target);
    if (!await partial.exists()) return 0;
    final length = await partial.length();
    if (release.size > 0 && length < release.size) return length;
    await partial.delete();
    return 0;
  }

  static Future<String> _digestOf(File file) async => (await sha256.bind(file.openRead()).first).toString();

  static Future<File> download(Stream<List<int>> bytes, File target, Release release, ProgressCallback onProgress, {int offset = 0}) async {
    await target.parent.create(recursive: true);
    if (offset > 0 && offset == release.size && await target.exists()) {
      if (await _digestOf(target) == release.sha256) return target;
      await target.delete();
      throw const UpdateException('ERR_UPDATE_INTEGRITY');
    }
    final partial = partialOf(target);
    final resuming = offset > 0 && await partial.exists() && await partial.length() == offset;
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    var received = 0;
    if (resuming) {
      await for (final chunk in partial.openRead()) {
        hasher.add(chunk);
        received += chunk.length;
      }
    } else if (offset > 0) {
      throw const UpdateException('ERR_UPDATE_DOWNLOAD');
    }
    final sink = partial.openWrite(mode: resuming ? FileMode.append : FileMode.write);
    try {
      await for (final chunk in bytes) {
        received += chunk.length;
        if (release.size > 0 && received > release.size) throw const UpdateException('ERR_UPDATE_SIZE_MISMATCH');
        hasher.add(chunk);
        sink.add(chunk);
        onProgress(received, release.size);
      }
    } finally {
      await sink.close();
    }
    if (release.size > 0 && received < release.size) throw const UpdateException('ERR_UPDATE_DOWNLOAD');
    hasher.close();
    if ((release.size > 0 && received != release.size) || digest.value.toString() != release.sha256) {
      await partial.delete();
      throw const UpdateException('ERR_UPDATE_INTEGRITY');
    }
    if (await target.exists()) await target.delete();
    return partial.rename(target.path);
  }

  static Future<int> activePatch(Directory patches, String version) async {
    final file = File(p.join(patches.path, activeManifest));
    if (!await file.exists()) return 0;
    final manifest = PatchManifest.decode(await file.readAsString());
    return manifest != null && manifest.version == version ? manifest.patch : 0;
  }

  static Future<void> activatePatch(Directory patches, File library, Release release) async {
    final name = 'libapp-${release.build}-${release.patch}.so';
    final destination = File(p.join(patches.path, name));
    if (library.path != destination.path) await library.rename(destination.path);
    final manifest = PatchManifest(version: '${release.version}+${release.build}', file: name, sha256: release.sha256, patch: release.patch);
    final temporary = File(p.join(patches.path, '$activeManifest.tmp'));
    await temporary.writeAsString(manifest.encode(), flush: true);
    await temporary.rename(p.join(patches.path, activeManifest));
    final attempts = File(p.join(patches.path, bootAttempts));
    if (await attempts.exists()) await attempts.delete();
    await for (final entity in patches.list()) {
      final base = p.basename(entity.path);
      if (entity is File && base.startsWith('libapp-') && base != name) await entity.delete();
    }
  }

  static Future<void> clearBootAttempts(Directory patches) async {
    final attempts = File(p.join(patches.path, bootAttempts));
    if (await attempts.exists()) await attempts.delete();
  }

  static String? safeEntryPath(String name) {
    final normalized = p.posix.normalize(name.replaceAll('\\', '/'));
    if (normalized.isEmpty || normalized == '.' || p.posix.isAbsolute(normalized) || normalized == '..' || normalized.startsWith('../')) return null;
    return normalized;
  }

  static Future<void> extractBundle(File archive, Directory destination) async {
    if (await destination.exists()) await destination.delete(recursive: true);
    await destination.create(recursive: true);
    final bytes = await archive.readAsBytes();
    final decoded = archive.path.toLowerCase().endsWith('.zip') ? ZipDecoder().decodeBytes(bytes) : TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
    final files = decoded.files.where((entry) => !entry.isDirectory).toList();
    if (files.any((entry) => entry.isSymbolicLink)) throw const UpdateException('ERR_UPDATE_ARCHIVE_INVALID');
    final paths = [for (final entry in files) safeEntryPath(entry.name)];
    if (paths.isEmpty || paths.contains(null)) throw const UpdateException('ERR_UPDATE_ARCHIVE_INVALID');
    final roots = {for (final path in paths) path!.split('/').first};
    final stripRoot = roots.length == 1 && paths.every((path) => path!.contains('/'));
    for (var index = 0; index < files.length; index++) {
      final relative = stripRoot ? paths[index]!.split('/').skip(1).join('/') : paths[index]!;
      final target = p.join(destination.path, relative);
      if (!p.isWithin(destination.path, target)) throw const UpdateException('ERR_UPDATE_ARCHIVE_INVALID');
      final file = File(target);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(files[index].readBytes() ?? const [], flush: true);
      if (files[index].mode & 0x49 != 0 && !Platform.isWindows) await Process.run('chmod', ['755', target]);
    }
  }

  static const replacedSuffix = '.old';
  static const _incomingSuffix = '.new';

  static Future<void> replaceInPlace(Directory staged, Directory bundle) async {
    final relatives = [
      await for (final entity in staged.list(recursive: true))
        if (entity is File) p.relative(entity.path, from: staged.path),
    ];
    for (final relative in relatives) {
      final target = File(p.join(bundle.path, relative));
      await target.parent.create(recursive: true);
      await File(p.join(staged.path, relative)).copy('${target.path}$_incomingSuffix');
    }
    for (final relative in relatives) {
      final target = File(p.join(bundle.path, relative));
      final incoming = File('${target.path}$_incomingSuffix');
      final replaced = File('${target.path}$replacedSuffix');
      if (await replaced.exists()) await replaced.delete();
      final existed = await target.exists();
      if (existed) await target.rename(replaced.path);
      try {
        await incoming.rename(target.path);
      } on FileSystemException {
        if (existed) await replaced.rename(target.path);
        rethrow;
      }
    }
    await staged.delete(recursive: true);
  }

  static Future<void> removeReplaced(Directory bundle) async {
    if (!await bundle.exists()) return;
    await for (final entity in bundle.list(recursive: true)) {
      if (entity is File && entity.path.endsWith(replacedSuffix)) {
        try {
          await entity.delete();
        } on FileSystemException {
          continue;
        }
      }
    }
  }

  static Future<void> swapBundle(Directory current, Directory staged) async {
    await restorePrevious(current);
    final previous = Directory('${current.path}.previous');
    if (await previous.exists()) await previous.delete(recursive: true);
    await previous.create(recursive: true);
    final names = [for (final entity in await staged.list().toList()) p.basename(entity.path)];
    final swapped = <String>[];
    try {
      for (final name in names) {
        final installed = p.join(current.path, name);
        if (await _exists(installed)) await _move(installed, p.join(previous.path, name));
        swapped.add(name);
        await _move(p.join(staged.path, name), installed);
      }
    } on FileSystemException {
      for (final name in swapped.reversed) {
        final installed = p.join(current.path, name);
        if (await _exists(installed) && !await _exists(p.join(staged.path, name))) await _move(installed, p.join(staged.path, name));
        final old = p.join(previous.path, name);
        if (await _exists(old)) await _move(old, installed);
      }
      rethrow;
    }
    await staged.delete(recursive: true);
  }

  static Future<int> restorePrevious(Directory current) async {
    final previous = Directory('${current.path}.previous');
    if (!await previous.exists()) return 0;
    return _merge(previous, current);
  }

  static Future<int> _merge(Directory from, Directory into) async {
    var restored = 0;
    for (final entity in await from.list().toList()) {
      final target = p.join(into.path, p.basename(entity.path));
      final kind = await FileSystemEntity.type(target, followLinks: false);
      if (kind == FileSystemEntityType.notFound) {
        await _move(entity.path, target);
        restored++;
      } else if (kind == FileSystemEntityType.directory && entity is Directory) {
        restored += await _merge(entity, Directory(target));
      }
    }
    return restored;
  }

  static Future<bool> _exists(String path) async => await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound;

  static Future<void> _move(String from, String to) async {
    switch (await FileSystemEntity.type(from, followLinks: false)) {
      case FileSystemEntityType.directory:
        await Directory(from).rename(to);
      case FileSystemEntityType.link:
        await Link(from).rename(to);
      default:
        await File(from).rename(to);
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
