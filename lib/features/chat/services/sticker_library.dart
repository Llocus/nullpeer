import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image/image.dart' as img;

import '../models/attachment.dart';
import 'media_service.dart';
import '../../../core/storage/device_secret_storage.dart';
import 'image_depth.dart';

class SavedSticker {
  SavedSticker({required this.attachment, this.words = '', required this.addedAt, int? updatedAt}) : updatedAt = updatedAt ?? addedAt;

  final Attachment attachment;
  final String words;
  final int addedAt;
  final int updatedAt;

  static const maxWords = 60;

  String get id => attachment.blobId;

  SavedSticker withWords(String value, int at) => SavedSticker(attachment: attachment, words: cleanWords(value), addedAt: addedAt, updatedAt: at);

  static String cleanWords(String value) {
    final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return (clean.length > maxWords ? clean.substring(0, maxWords) : clean).trimRight();
  }

  Map<String, dynamic> toJson() => {'attachment': attachment.toJson(), if (words.isNotEmpty) 'words': words, 'added_at': addedAt, 'updated_at': updatedAt};

  static SavedSticker? fromJson(Object? json) {
    if (json is! Map) return null;
    final attachment = Attachment.fromJson(json['attachment']);
    final words = json['words'] ?? '';
    final addedAt = json['added_at'];
    final updatedAt = json['updated_at'] ?? addedAt;
    if (attachment == null || !attachment.isImage || words is! String || addedAt is! int || updatedAt is! int) return null;
    return SavedSticker(attachment: attachment, words: cleanWords(words), addedAt: addedAt, updatedAt: updatedAt);
  }
}

class StickerFailure implements Exception {
  const StickerFailure(this.code);

  final String code;
}

typedef StickerVersion = ({int at, bool removed});

class StickerLibrary {
  StickerLibrary(this.userId, {FlutterSecureStorage? storage, int Function()? clock})
    : _storage = storage ?? const DeviceSecretStorage(),
      _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String userId;
  final FlutterSecureStorage _storage;
  final int Function() _clock;
  List<SavedSticker>? _stickers;
  Map<String, int> _removed = {};
  final _local = StreamController<void>.broadcast();
  final _remote = StreamController<void>.broadcast();
  Future<void> _pending = Future.value();

  static const maxStickers = 300;
  static const maxRemoved = 500;
  static const side = 512;
  static const maxAnimatedBytes = 3 << 20;
  static const maxSourceBytes = 20 << 20;

  String get _key => 'nullpeer.stickers.$userId';

  Stream<void> get localChanges => _local.stream;

  Stream<void> get remoteChanges => _remote.stream;

  int _now() {
    final now = _clock();
    final latest = [for (final sticker in _stickers ?? const <SavedSticker>[]) sticker.updatedAt, ..._removed.values].fold(0, (a, b) => a > b ? a : b);
    return now > latest ? now : latest + 1;
  }

  Future<List<SavedSticker>> load() async {
    final cached = _stickers;
    if (cached != null) return List.unmodifiable(cached);
    final raw = await _storage.read(key: _key);
    final decoded = raw == null ? null : jsonDecode(raw);
    final items = decoded is Map ? decoded['stickers'] : decoded;
    final removed = decoded is Map ? decoded['removed'] : null;
    _removed = {
      if (removed is Map)
        for (final entry in removed.entries)
          if (entry.key is String && entry.value is int) entry.key as String: entry.value as int,
    };
    final stickers = [
      if (items is List)
        for (final item in items) ?SavedSticker.fromJson(item),
    ]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    _stickers = stickers;
    return List.unmodifiable(stickers);
  }

  Future<void> _save(List<SavedSticker> stickers, {bool remote = false}) async {
    stickers.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    _stickers = stickers;
    if (_removed.length > maxRemoved) {
      final oldest = _removed.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      _removed = Map.fromEntries(oldest.take(maxRemoved));
    }
    await _storage.write(
      key: _key,
      value: jsonEncode({
        'stickers': [for (final sticker in stickers) sticker.toJson()],
        'removed': _removed,
      }),
    );
    final changes = remote ? _remote : _local;
    if (!changes.isClosed) changes.add(null);
  }

  Future<void> close() async {
    await _local.close();
    await _remote.close();
  }

  Future<T> _serial<T>(Future<T> Function() change) {
    final result = _pending.then((_) => change());
    _pending = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  bool contains(Attachment attachment) => _stickers?.any((sticker) => sticker.attachment.digest == attachment.digest) ?? false;

  Future<SavedSticker> add(Attachment attachment, {String words = ''}) => _serial(() => _add(attachment, words));

  Future<SavedSticker> _add(Attachment attachment, String words) async {
    if (!attachment.isImage) throw const StickerFailure('ERR_STICKER_NOT_IMAGE');
    final current = [...await load()];
    final existing = current.where((sticker) => sticker.attachment.digest == attachment.digest).firstOrNull;
    if (existing != null) return existing;
    if (current.length >= maxStickers) throw const StickerFailure('ERR_STICKER_LIMIT');
    final at = _now();
    final sticker = SavedSticker(attachment: attachment, words: SavedSticker.cleanWords(words), addedAt: at);
    _removed.remove(sticker.id);
    await _save([sticker, ...current]);
    return sticker;
  }

  Future<void> setWords(String id, String words) => _serial(() => _setWords(id, words));

  Future<void> _setWords(String id, String words) async {
    final current = await load();
    final at = _now();
    await _save([for (final sticker in current) sticker.id == id ? sticker.withWords(words, at) : sticker]);
  }

  Future<SavedSticker?> remove(String id) => _serial(() => _remove(id));

  Future<SavedSticker?> _remove(String id) async {
    final current = [...await load()];
    final index = current.indexWhere((sticker) => sticker.id == id);
    if (index < 0) return null;
    final removed = current.removeAt(index);
    _removed[id] = _now();
    await _save(current);
    return removed;
  }

  Future<Map<String, StickerVersion>> versions() async {
    final current = await load();
    return {
      for (final entry in _removed.entries) entry.key: (at: entry.value, removed: true),
      for (final sticker in current) sticker.id: (at: sticker.updatedAt, removed: false),
    };
  }

  Future<List<SavedSticker>> byIds(Iterable<String> ids) async {
    final wanted = ids.toSet();
    return [
      for (final sticker in await load())
        if (wanted.contains(sticker.id)) sticker,
    ];
  }

  Future<List<SavedSticker>> merge({Iterable<SavedSticker> stickers = const [], Map<String, int> removed = const {}}) =>
      _serial(() => _merge(stickers, removed));

  Future<List<SavedSticker>> _merge(Iterable<SavedSticker> stickers, Map<String, int> removed) async {
    final current = [...await load()];
    final mine = await versions();
    final added = <SavedSticker>[];
    var changed = false;
    for (final entry in removed.entries) {
      final local = mine[entry.key];
      if (local != null && local.at >= entry.value) continue;
      current.removeWhere((sticker) => sticker.id == entry.key);
      _removed[entry.key] = entry.value;
      changed = true;
    }
    for (final sticker in stickers) {
      final local = mine[sticker.id];
      if (local != null && (local.at > sticker.updatedAt || (local.at == sticker.updatedAt && local.removed))) continue;
      if ((removed[sticker.id] ?? -1) >= sticker.updatedAt) continue;
      final index = current.indexWhere((item) => item.id == sticker.id);
      if (index >= 0) {
        current[index] = sticker;
      } else {
        if (current.length >= maxStickers || current.any((item) => item.attachment.digest == sticker.attachment.digest)) continue;
        current.add(sticker);
        added.add(sticker);
      }
      _removed.remove(sticker.id);
      changed = true;
    }
    if (changed) await _save(current, remote: true);
    return added;
  }

  static Future<PreparedFile> prepare(Uint8List bytes) async {
    if (bytes.length > maxSourceBytes) throw const StickerFailure('ERR_FILE_TOO_LARGE');
    final result = await compute(_process, bytes);
    if (result == null) throw const StickerFailure('ERR_STICKER_NOT_IMAGE');
    final (data, mime, width, height, preview) = result;
    return PreparedFile(
      bytes: data,
      name: switch (mime) {
        'image/gif' => 'sticker.gif',
        'image/webp' => 'sticker.webp',
        _ => 'sticker.png',
      },
      mime: mime,
      kind: AttachmentKind.image,
      width: width,
      height: height,
      preview: preview,
    );
  }

  static (Uint8List, String, int, int, String)? _process(Uint8List bytes) {
    final gif = img.GifDecoder().isValidFile(bytes);
    final webp = !gif && img.WebPDecoder().isValidFile(bytes);
    final decoded = gif
        ? img.decodeGif(bytes)
        : webp
        ? img.decodeWebP(bytes)
        : img.decodeImage(bytes);
    if (decoded == null) return null;
    final animated = (gif || webp) && decoded.numFrames > 1;
    final still = ImageDepth.narrow(animated ? decoded.frames.first : img.bakeOrientation(decoded));
    final scale = side / (still.width > still.height ? still.width : still.height);
    final width = (still.width * (scale < 1 ? scale : 1)).round().clamp(1, side);
    final height = (still.height * (scale < 1 ? scale : 1)).round().clamp(1, side);
    final thumbnail = img.copyResize(still, width: width >= height ? 48 : null, height: height > width ? 48 : null);
    final preview = base64Encode(img.encodePng(thumbnail));
    if (animated) {
      if (bytes.length <= maxAnimatedBytes && decoded.width <= side && decoded.height <= side) {
        return (bytes, webp ? 'image/webp' : 'image/gif', decoded.width, decoded.height, preview);
      }
      final resized = img.copyResize(decoded, width: width, height: height);
      final encoded = img.encodeGif(resized);
      if (encoded.length <= maxAnimatedBytes) return (encoded, 'image/gif', width, height, preview);
    }
    final resized = img.copyResize(still, width: width, height: height, interpolation: img.Interpolation.average);
    resized.exif = img.ExifData();
    return (img.encodePng(resized, level: 6), 'image/png', width, height, preview);
  }
}
