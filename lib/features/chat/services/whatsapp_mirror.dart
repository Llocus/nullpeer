import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/storage/device_secret_storage.dart';
import '../models/attachment.dart';
import 'folder_stickers.dart';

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
typedef MirrorFetch = Future<void> Function(Attachment attachment);
typedef MirrorStore = Future<Attachment> Function(Uint8List bytes);

class WhatsAppMirror {
  WhatsAppMirror(this.userId, {FlutterSecureStorage? storage}) : _storage = storage ?? const DeviceSecretStorage();

  final String userId;
  final FlutterSecureStorage _storage;
  MirrorSend? _send;
  MirrorFetch? _fetch;
  MirrorStore? _store;
  Future<List<FolderSticker>> Function()? _list;
  Future<Uint8List?> Function(FolderSticker sticker)? _read;
  Map<String, MirroredSticker>? _local;
  Map<String, MirroredSticker>? _remote;
  final _changes = StreamController<void>.broadcast();
  Future<void>? _refreshing;
  Future<void> _fetching = Future.value();

  static const maxItems = 300;
  static const maxBatchBytes = 150 << 10;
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
    required MirrorFetch fetch,
    required MirrorStore store,
    required Future<List<FolderSticker>> Function() list,
    required Future<Uint8List?> Function(FolderSticker sticker) read,
  }) {
    _send = send;
    _fetch = fetch;
    _store = store;
    _list = list;
    _read = read;
  }

  void detach() {
    _send = null;
    _fetch = null;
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

  Future<void> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    final list = _list;
    final read = _read;
    final store = _store;
    if (list == null || read == null || store == null) return;
    final found = (await list()).take(maxItems).toList();
    final local = await _locals();
    if (found.isEmpty) {
      if (local.isEmpty) return;
      local.clear();
      await _save(_localKey, local);
      return;
    }
    final next = <String, MirroredSticker>{};
    var changed = false;
    for (final sticker in found) {
      final key = '${sticker.name}|${sticker.modified}';
      if (!keyPattern.hasMatch(key)) continue;
      final known = local[key];
      if (known != null) {
        next[key] = known;
        continue;
      }
      try {
        final bytes = await read(sticker);
        if (bytes == null) continue;
        next[key] = MirroredSticker(key: key, attachment: await store(bytes));
        changed = true;
      } on Exception {
        continue;
      }
    }
    if (changed || next.length != local.length) {
      _local = next;
      await _save(_localKey, next);
    }
    await announce();
  }

  Future<void> announce() async {
    final send = _send;
    final local = await _locals();
    if (send == null || local.isEmpty) return;
    await send(digestFrame, {'keys': local.keys.toList()});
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
    if (keys is! List || keys.length > maxItems || send == null) return;
    final local = await _locals();
    var batch = <Map<String, dynamic>>[];
    var bytes = 0;
    for (final key in keys.whereType<String>()) {
      final item = local[key];
      if (item == null) continue;
      final json = item.toJson();
      final size = jsonEncode(json).length;
      if (batch.isNotEmpty && bytes + size > maxBatchBytes) {
        await send(itemsFrame, {'items': batch});
        batch = [];
        bytes = 0;
      }
      batch.add(json);
      bytes += size;
    }
    if (batch.isNotEmpty) await send(itemsFrame, {'items': batch});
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
    final fetch = _fetch;
    if (fetch == null) return;
    _fetching = _fetching.then((_) async {
      for (final sticker in added) {
        try {
          await fetch(sticker.attachment);
        } on Object {
          continue;
        }
      }
    });
  }

  Future<void> close() => _changes.close();
}
