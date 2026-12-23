import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PhoneGallery {
  const PhoneGallery();

  static const _channel = MethodChannel('nullpeer/gallery');
  static final Set<String> _captured = {};

  static bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void captured(String path) {
    if (available && path.isNotEmpty) _captured.add(path);
  }

  static bool takeCaptured(String path) => _captured.remove(path);

  static const _extensions = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/gif': 'gif',
    'image/webp': 'webp',
    'image/bmp': 'bmp',
    'image/heic': 'heic',
    'image/heif': 'heif',
    'video/mp4': 'mp4',
    'video/webm': 'webm',
    'video/quicktime': 'mov',
  };

  static bool accepts(String mime) => _extensions.containsKey(mime);

  static String nameFor(String id, String mime, DateTime at) {
    String two(int value) => value.toString().padLeft(2, '0');
    final day = '${at.year}${two(at.month)}${two(at.day)}';
    final tag = id.length > 12 ? id.substring(0, 12) : id;
    return 'NullPeer_${day}_$tag.${_extensions[mime]}';
  }

  Future<bool> save(String path, {required String name, required String mime, required DateTime at}) async {
    if (!available || path.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('save', {'path': path, 'name': name, 'mime': mime, 'takenAt': at.millisecondsSinceEpoch}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
