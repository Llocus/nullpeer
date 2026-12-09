import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

bool get canExportText => true;

bool get canOpenMediaFolder => false;

String chosenMediaFolder = '';

Future<bool> openMediaFolder() async => false;

Future<String> mediaFolderPath() async => '';

Future<String> prepareDownloadPath(String fileName) async => fileName;

Future<String?> exportText(String fileName, String content) => saveFile(fileName, utf8.encode(content));

Future<String> saveFile(String fileName, List<int> bytes, {bool private = false}) async {
  final blob = web.Blob([Uint8List.fromList(bytes).toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream'));
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..click();
  web.URL.revokeObjectURL(url);
  return fileName;
}
