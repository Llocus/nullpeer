import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import 'sticker_library.dart';

class StickerPack {
  const StickerPack({required this.title, required this.stickers});

  final String title;
  final List<Uint8List> stickers;

  static const maxStickers = 120;
  static const maxTotalBytes = 120 << 20;
  static const _images = {'webp', 'png', 'gif', 'jpg', 'jpeg'};

  static bool isPack(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.wastickers') || lower.endsWith('.zip');
  }

  static Future<StickerPack> read(Uint8List bytes) async {
    final pack = await compute(_read, bytes);
    if (pack == null || pack.stickers.isEmpty) throw const StickerFailure('ERR_STICKER_PACK');
    return pack;
  }

  static StickerPack? _read(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      return null;
    }
    final files = {
      for (final file in archive.files)
        if (file.isFile && !file.name.startsWith('__MACOSX/') && !_base(file.name).startsWith('.')) file.name: file,
    };
    var title = '';
    final tray = <String>{};
    final listed = <String>[];
    final contents = files.entries.where((entry) => _base(entry.key) == 'contents.json').firstOrNull;
    if (contents != null) {
      final json = _json(contents.value);
      final packs = json is Map ? json['sticker_packs'] : null;
      final first = packs is List && packs.isNotEmpty ? packs.first : null;
      if (first is Map) {
        if (first['name'] is String) title = first['name'] as String;
        if (first['tray_image_file'] is String) tray.add(first['tray_image_file'] as String);
        for (final sticker in first['stickers'] is List ? first['stickers'] as List : const []) {
          if (sticker is Map && sticker['image_file'] is String) listed.add(sticker['image_file'] as String);
        }
      }
    }
    final titleFile = files.entries.where((entry) => _base(entry.key) == 'title.txt').firstOrNull;
    if (title.isEmpty && titleFile != null) title = _text(titleFile.value);
    final trayFile = files.entries.where((entry) => _base(entry.key) == 'tray.txt').firstOrNull;
    if (trayFile != null) tray.add(_text(trayFile.value));
    final names = listed.isNotEmpty
        ? [for (final name in listed) ?files.keys.where((key) => key == name || _base(key) == name).firstOrNull]
        : (files.keys.where((name) => _images.contains(_extension(name)) && !_isTray(name, tray)).toList()..sort());
    final stickers = <Uint8List>[];
    var total = 0;
    for (final name in names) {
      if (stickers.length >= maxStickers) break;
      final file = files[name]!;
      if (file.size > StickerLibrary.maxSourceBytes || total + file.size > maxTotalBytes) continue;
      final content = file.readBytes();
      if (content == null || content.isEmpty) continue;
      total += content.length;
      stickers.add(Uint8List.fromList(content));
    }
    return StickerPack(title: title.trim(), stickers: stickers);
  }

  static bool _isTray(String name, Set<String> tray) {
    final base = _base(name);
    return tray.contains(name) || tray.contains(base) || base.toLowerCase().startsWith('tray');
  }

  static String _base(String name) => name.split('/').last;

  static String _extension(String name) {
    final base = _base(name);
    final dot = base.lastIndexOf('.');
    return dot < 0 ? '' : base.substring(dot + 1).toLowerCase();
  }

  static String _text(ArchiveFile file) {
    final bytes = file.readBytes();
    if (bytes == null || bytes.length > 4096) return '';
    return utf8.decode(bytes, allowMalformed: true).trim();
  }

  static Object? _json(ArchiveFile file) {
    final bytes = file.readBytes();
    if (bytes == null || bytes.length > 1 << 20) return null;
    try {
      return jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } on FormatException {
      return null;
    }
  }
}
