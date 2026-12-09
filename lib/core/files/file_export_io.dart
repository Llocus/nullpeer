import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

bool get canExportText => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

Future<String?> exportText(String fileName, String content) async {
  if (!canExportText) return null;
  return saveFile(fileName, utf8.encode(content), private: true);
}

bool get canOpenMediaFolder => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

String chosenMediaFolder = '';

Future<Directory> defaultMediaFolder() async {
  final base = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  return Directory(p.join(base.path, 'NullPeer'));
}

Future<Directory> mediaFolder() async {
  final chosen = chosenMediaFolder;
  if (chosen.isNotEmpty && Directory(chosen).existsSync()) return Directory(chosen);
  final directory = await defaultMediaFolder();
  await directory.create(recursive: true);
  return directory;
}

Future<String> mediaFolderPath() async => (await mediaFolder()).path;

Future<bool> openMediaFolder() async {
  if (!canOpenMediaFolder) return false;
  final folder = (await mediaFolder()).path;
  final (command, arguments) = Platform.isWindows ? ('explorer.exe', [folder]) : (Platform.isMacOS ? ('open', [folder]) : ('xdg-open', [folder]));
  try {
    await Process.start(command, arguments, mode: ProcessStartMode.detached);
    return true;
  } on ProcessException {
    return false;
  }
}

Future<String> prepareDownloadPath(String fileName) async {
  final directory = await mediaFolder();
  final extension = p.extension(fileName);
  final stem = p.basenameWithoutExtension(fileName);
  var file = File(p.join(directory.path, fileName));
  for (var copy = 1; await file.exists(); copy++) {
    file = File(p.join(directory.path, '$stem ($copy)$extension'));
  }
  return file.path;
}

Future<String> saveFile(String fileName, List<int> bytes, {bool private = false}) async {
  final path = await prepareDownloadPath(fileName);
  final file = File(path);
  await file.writeAsBytes(bytes, flush: true);
  if (private && !Platform.isWindows) await Process.run('chmod', ['600', file.path]);
  return file.path;
}
