import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FolderSticker {
  const FolderSticker({required this.ref, required this.name, required this.modified});

  final String ref;
  final String name;
  final int modified;
}

class FolderStickers {
  FolderStickers({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('nullpeer/folders');

  final MethodChannel _channel;

  static const maxListed = 600;
  static const _key = 'nullpeer.whatsapp_stickers_folder';
  static const whatsappFolder =
      'content://com.android.externalstorage.documents/document/primary%3AAndroid%2Fmedia%2Fcom.whatsapp%2FWhatsApp%2FMedia%2FWhatsApp%20Stickers';
  static const _extensions = {'webp', 'png', 'gif'};

  static bool get available => !kIsWeb;

  static bool get _android => !kIsWeb && Platform.isAndroid;

  Future<String?> folder() async {
    if (!available) return null;
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved == null) return null;
    if (_android) {
      final granted = await _channel.invokeListMethod<String>('granted') ?? const [];
      return granted.contains(saved) ? saved : null;
    }
    return await Directory(saved).exists() ? saved : null;
  }

  Future<String?> choose() async {
    if (!available) return null;
    final chosen = _android ? await _channel.invokeMethod<String>('pick', {'initial': whatsappFolder}) : await getDirectoryPath();
    if (chosen == null || chosen.isEmpty) return null;
    await (await SharedPreferences.getInstance()).setString(_key, chosen);
    return chosen;
  }

  Future<void> forget() async => (await SharedPreferences.getInstance()).remove(_key);

  Future<List<FolderSticker>> list(String folder) async {
    final List<FolderSticker> stickers;
    if (_android) {
      final raw = await _channel.invokeListMethod<Object?>('list', {'uri': folder}) ?? const [];
      stickers = [
        for (final item in raw)
          if (item is Map && item['uri'] is String && item['name'] is String && _image(item['name'] as String))
            FolderSticker(ref: item['uri'] as String, name: item['name'] as String, modified: (item['modified'] as num?)?.toInt() ?? 0),
      ];
    } else {
      stickers = [];
      await for (final entity in Directory(folder).list()) {
        if (entity is File && _image(entity.path)) {
          stickers.add(FolderSticker(ref: entity.path, name: entity.uri.pathSegments.last, modified: (await entity.lastModified()).millisecondsSinceEpoch));
        }
      }
    }
    stickers.sort((a, b) => b.modified.compareTo(a.modified));
    return stickers.take(maxListed).toList();
  }

  Future<Uint8List?> read(FolderSticker sticker) async {
    if (_android) return _channel.invokeMethod<Uint8List>('read', {'uri': sticker.ref});
    final file = File(sticker.ref);
    return await file.exists() ? file.readAsBytes() : null;
  }

  static bool _image(String name) {
    final dot = name.lastIndexOf('.');
    return dot >= 0 && _extensions.contains(name.substring(dot + 1).toLowerCase());
  }
}
