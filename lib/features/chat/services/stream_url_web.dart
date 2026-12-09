import 'dart:typed_data';

import '../../../core/files/temporary_file.dart';
import 'media_service.dart';

const canStreamMedia = false;

Future<String?> streamUrl(StreamedMedia media) async => null;

Future<String?> bytesUrl(String key, Uint8List bytes, String name, String mime) => writeTemporary(name, bytes, mime: mime);

Future<void> releaseUrl(String url) => deleteTemporary(url);

Future<bool> openInSystemPlayer(String url) async => false;
