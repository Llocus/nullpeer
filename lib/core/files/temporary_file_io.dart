import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> temporaryPath(String name) async {
  final directory = Directory(p.join((await getTemporaryDirectory()).path, 'nullpeer'));
  await directory.create(recursive: true);
  return p.join(directory.path, name);
}

Future<String> writeTemporary(String name, List<int> bytes, {String mime = ''}) async {
  final path = await temporaryPath(name);
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}

Future<void> deleteTemporary(String path) async {
  try {
    await File(path).delete();
  } on PathNotFoundException {
    return;
  }
}
