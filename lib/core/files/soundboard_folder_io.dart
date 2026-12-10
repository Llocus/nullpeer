import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'file_export_io.dart';

const soundboardExtensions = {'.mp3', '.wav', '.ogg', '.oga', '.m4a', '.aac', '.flac', '.opus'};

bool get soundboardFolderAvailable => true;

bool get _desktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

Future<Directory> soundboardDirectory() async {
  final base = _desktop ? (await mediaFolder()).path : (await getApplicationSupportDirectory()).path;
  final directory = Directory(p.join(base, 'Soundboard'));
  await directory.create(recursive: true);
  return directory;
}

Future<List<(String, String)>> listSoundboardFiles() async {
  try {
    final directory = await soundboardDirectory();
    final files = [
      for (final entity in directory.listSync())
        if (entity is File && soundboardExtensions.contains(p.extension(entity.path).toLowerCase())) (p.basenameWithoutExtension(entity.path), entity.path),
    ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    return files;
  } on FileSystemException {
    return const [];
  }
}

Future<Uint8List?> readSoundboardFile(String path) async {
  try {
    final file = File(path);
    if (await file.length() > 1 << 20) return null;
    return await file.readAsBytes();
  } on FileSystemException {
    return null;
  }
}

Future<String?> addSoundboardFile(String name, Uint8List bytes) async {
  final extension = p.extension(name).toLowerCase();
  if (!soundboardExtensions.contains(extension)) return null;
  final directory = await soundboardDirectory();
  final stem = p.basenameWithoutExtension(name).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  var target = p.join(directory.path, '$stem$extension');
  for (var index = 2; File(target).existsSync(); index++) {
    target = p.join(directory.path, '$stem ($index)$extension');
  }
  await File(target).writeAsBytes(bytes, flush: true);
  return target;
}

Future<void> deleteSoundboardFile(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}

Future<bool> openSoundboardFolder() async {
  if (!_desktop) return false;
  final folder = (await soundboardDirectory()).path;
  final (command, arguments) = Platform.isWindows ? ('explorer.exe', [folder]) : (Platform.isMacOS ? ('open', [folder]) : ('xdg-open', [folder]));
  try {
    await Process.start(command, arguments, mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  }
}
