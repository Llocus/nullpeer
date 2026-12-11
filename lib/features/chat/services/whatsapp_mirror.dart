import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/storage/device_secret_storage.dart';
import '../models/attachment.dart';
import 'folder_stickers.dart';
import 'media_service.dart';

class MirroredSticker {
  const MirroredSticker({required this.key, required this.attachment});

  final String key;
  final Attachment attachment;

  int get modified => int.tryParse(key.substring(key.lastIndexOf('|') + 1)) ?? 0;

  Map<String, dynamic> toJson() => {'k': key, 'a': attachment.toJson()};

  static MirroredSticker? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['k'];
    final attachment = Attachment.fromJson(json['a']);
    if (key is! String || !WhatsAppMirror.keyPattern.hasMatch(key) || attachment == null || !attachment.isImage) return null;
    return MirroredSticker(key: key, attachment: attachment);
  }
}

typedef MirrorSend = Future<bool> Function(String type, Map<String, dynamic> body);
typedef MirrorStore = Future<Attachment> Function(Uint8List bytes);

class WhatsAppMirror {
  WhatsAppMirror(this.userId, {FlutterSecureStorage? storage}) : _storage = storage ?? const DeviceSecretStorage();

  final String userId;
  final FlutterSecureStorage _storage;
  MirrorSend? _send;
  MirrorStore? _store;
  Future<List<FolderSticker>> Function()? _list;
  Future<Uint8List?> Function(FolderSticker sticker)? _read;
  Map<String, MirroredSticker>? _local;
  Map<String, MirroredSticker>? _remote;
  final _changes = StreamController<void>.broadcast();
  Future<void>? _refreshing;

  static const maxItems = 300;
  static const maxBatchBytes = 150 << 10;
  static const batchItems = 20;
  static const digestFrame = 'wa_digest';
  static const wantFrame = 'wa_want';
  static const itemsFrame = 'wa_items';
  static const frames = [digestFrame, wantFrame, itemsFrame];
  static final keyPattern = RegExp(r'^[^\u0000-\u001f/\\]{1,160}\|\d{1,16}$');

  String get _localKey => 'nullpeer.wa_local.$userId';
  String get _remoteKey => 'nullpeer.wa_remote.$userId';

  Stream<void> get changes => _changes.stream;

  void attach({
    required MirrorSend send,
    required MirrorStore store,
    required Future<List<FolderSticker>> Function() list,
    required Future<Uint8List?> Function(FolderSticker sticker) read,
  }) {
    _send = send;
    _store = store;
    _list = list;
    _read = read;
  }

  void detach() {
    _send = null;
    _store = null;
    _list = null;
    _read = null;
  }

  Future<Map<String, MirroredSticker>> _load(String key) async {
    final raw = await _storage.read(key: key);
    final decoded = raw == null ? null : jsonDecode(raw);
    return {
      if (decoded is List)
        for (final item in decoded)
          if (MirroredSticker.fromJson(item) case final sticker?) sticker.key: sticker,
    };
  }

  Future<void> _save(String key, Map<String, MirroredSticker> items) =>
      _storage.write(key: key, value: jsonEncode([for (final item in items.values) item.toJson()]));

  Future<Map<String, MirroredSticker>> _locals() async => _local ??= await _load(_localKey);

  Future<Map<String, MirroredSticker>> _remotes() async => _remote ??= await _load(_remoteKey);

  Future<List<MirroredSticker>> mirrored() async => (await _remotes()).values.toList()..sort((a, b) => b.modified.compareTo(a.modified));

  Future<Set<String>> blobIds() async => {
    for (final item in [...(await _locals()).values, ...(await _remotes()).values]) item.attachment.blobId,
  };

  Map<String, FolderSticker>? _found;

  Future<void> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<Map<String, FolderSticker>> _listFolder() async {
    final list = _list;
    if (list == null) return _found ?? const {};
    final found = <String, FolderSticker>{
      for (final sticker in (await list()).take(maxItems))
        if (keyPattern.hasMatch('${sticker.name}|${sticker.modified}')) '${sticker.name}|${sticker.modified}': sticker,
    };
    _found = found;
    final local = await _locals();
    final stale = local.keys.where((key) => !found.containsKey(key)).toList();
    if (stale.isNotEmpty) {
      for (final key in stale) {
        local.remove(key);
      }
      await _save(_localKey, local);
    }
    return found;
  }

  Future<void> _refresh() async {
    if (_list == null) return;
    await _listFolder();
    await announce();
  }

  Future<void> announce() async {
    final send = _send;
    final found = _found;
    if (send == null || found == null || found.isEmpty) return;
    await send(digestFrame, {'keys': found.keys.toList()});
  }

  void peerReady(String user) {
    if (user == userId) unawaited(announce());
  }

  Future<void> onFrame(String sender, String type, Map<String, dynamic> body) async {
    if (sender != userId) return;
    switch (type) {
      case digestFrame:
        await _onDigest(body);
      case wantFrame:
        await _onWant(body);
      case itemsFrame:
        await _onItems(body);
    }
  }

  Future<void> _onDigest(Map<String, dynamic> body) async {
    final keys = body['keys'];
    if (keys is! List || keys.isEmpty || keys.length > maxItems) return;
    final listed = {
      for (final key in keys)
        if (key is String && keyPattern.hasMatch(key)) key,
    };
    final remote = await _remotes();
    final stale = remote.keys.where((key) => !listed.contains(key)).toList();
    if (stale.isNotEmpty) {
      for (final key in stale) {
        remote.remove(key);
      }
      await _save(_remoteKey, remote);
      if (!_changes.isClosed) _changes.add(null);
    }
    final wanted = listed.where((key) => !remote.containsKey(key)).toList();
    if (wanted.isNotEmpty) await _send?.call(wantFrame, {'keys': wanted});
  }

  Future<void> _onWant(Map<String, dynamic> body) async {
    final keys = body['keys'];
    final send = _send;
    final read = _read;
    final store = _store;
    if (keys is! List || keys.length > maxItems || send == null || read == null || store == null) return;
    final local = await _locals();
    final found = _found ?? await _listFolder();
    var batch = <Map<String, dynamic>>[];
    var bytes = 0;
    var stored = false;
    Future<void> flush() async {
      if (stored) {
        await _save(_localKey, local);
        stored = false;
      }
      if (batch.isEmpty) return;
      await send(itemsFrame, {'items': batch});
      batch = [];
      bytes = 0;
    }

    for (final key in keys.whereType<String>()) {
      var item = local[key];
      if (item == null) {
        final source = found[key];
        if (source == null) continue;
        try {
          final data = await read(source);
          if (data == null) continue;
          item = MirroredSticker(key: key, attachment: await store(data));
        } on Exception {
          continue;
        }
        local[key] = item;
        stored = true;
      }
      final json = item.toJson();
      final size = jsonEncode(json).length;
      if (batch.isNotEmpty && (bytes + size > maxBatchBytes || batch.length >= batchItems)) await flush();
      batch.add(json);
      bytes += size;
    }
    await flush();
  }

  Future<void> _onItems(Map<String, dynamic> body) async {
    final items = body['items'];
    if (items is! List || items.length > maxItems) return;
    final remote = await _remotes();
    final added = <MirroredSticker>[];
    for (final item in items) {
      final sticker = MirroredSticker.fromJson(item);
      if (sticker == null || remote.containsKey(sticker.key) || remote.length >= maxItems) continue;
      remote[sticker.key] = sticker;
      added.add(sticker);
    }
    if (added.isEmpty) return;
    await _save(_remoteKey, remote);
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> close() => _changes.close();

  static const maxFileBytes = 3 << 20;

  static PreparedFile? rawFile(Uint8List bytes) {
    if (bytes.length < 30 || bytes.length > maxFileBytes) return null;
    final size = imageSize(bytes);
    if (size == null) return null;
    final (mime, extension) = switch (bytes[0]) {
      0x52 => ('image/webp', 'webp'),
      0x89 => ('image/png', 'png'),
      _ => ('image/gif', 'gif'),
    };
    return PreparedFile(bytes: bytes, name: 'sticker.$extension', mime: mime, kind: AttachmentKind.image, width: size.$1, height: size.$2);
  }

  static (int, int)? imageSize(Uint8List bytes) {
    int at(int index) => index < bytes.length ? bytes[index] : 0;
    String tag(int index, int length) => String.fromCharCodes(bytes.sublist(index, index + length));
    if (bytes.length >= 30 && tag(0, 4) == 'RIFF' && tag(8, 4) == 'WEBP') {
      switch (tag(12, 4)) {
        case 'VP8X':
          return (1 + (at(24) | at(25) << 8 | at(26) << 16), 1 + (at(27) | at(28) << 8 | at(29) << 16));
        case 'VP8 ':
          return ((at(26) | at(27) << 8) & 0x3fff, (at(28) | at(29) << 8) & 0x3fff);
        case 'VP8L':
          final bits = at(21) | at(22) << 8 | at(23) << 16 | at(24) << 24;
          return (1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff));
      }
      return null;
    }
    if (bytes.length >= 24 && at(0) == 0x89 && tag(1, 3) == 'PNG') {
      return (at(16) << 24 | at(17) << 16 | at(18) << 8 | at(19), at(20) << 24 | at(21) << 16 | at(22) << 8 | at(23));
    }
    if (bytes.length >= 10 && tag(0, 3) == 'GIF') return (at(6) | at(7) << 8, at(8) | at(9) << 8);
    return null;
  }
}
