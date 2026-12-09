import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<String> temporaryPath(String name) async => '';

Future<String> writeTemporary(String name, List<int> bytes, {String mime = 'audio/wav'}) async =>
    web.URL.createObjectURL(web.Blob([Uint8List.fromList(bytes).toJS].toJS, web.BlobPropertyBag(type: mime)));

Future<void> deleteTemporary(String path) async {
  if (path.startsWith('blob:')) web.URL.revokeObjectURL(path);
}
