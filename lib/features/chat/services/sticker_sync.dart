import 'dart:async';
import 'dart:convert';

import '../models/attachment.dart';
import 'sticker_library.dart';

typedef StickerSend = Future<bool> Function(String type, Map<String, dynamic> body);
typedef StickerFetch = Future<void> Function(Attachment attachment);

class StickerSync {
  StickerSync({required this.userId, required this.library, required this.send, required this.fetch}) {
    _changes = library.localChanges.listen((_) => unawaited(announce()));
  }

  final String userId;
  final StickerLibrary library;
  final StickerSend send;
  final StickerFetch fetch;
  late final StreamSubscription<void> _changes;

  static const digestFrame = 'sticker_digest';
  static const wantFrame = 'sticker_want';
  static const itemsFrame = 'sticker_items';
  static const frames = [digestFrame, wantFrame, itemsFrame];
  static const maxBatchBytes = 150 << 10;
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  Future<void> announce({bool reply = false}) async {
    final versions = await library.versions();
    await send(digestFrame, {
      'v': {for (final entry in versions.entries) entry.key: entry.value.removed ? -entry.value.at : entry.value.at},
      if (reply) 'r': true,
    });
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
    final raw = body['v'];
    if (raw is! Map || raw.length > StickerLibrary.maxStickers + StickerLibrary.maxRemoved) return;
    final theirs = <String, StickerVersion>{
      for (final entry in raw.entries)
        if (entry.key is String && _idPattern.hasMatch(entry.key as String) && entry.value is int && entry.value != 0)
          entry.key as String: (at: (entry.value as int).abs(), removed: (entry.value as int) < 0),
    };
    final mine = await library.versions();
    final removed = <String, int>{};
    final wanted = <String>[];
    for (final entry in theirs.entries) {
      final local = mine[entry.key];
      if (local != null && local.at >= entry.value.at) continue;
      if (entry.value.removed) {
        removed[entry.key] = entry.value.at;
      } else {
        wanted.add(entry.key);
      }
    }
    if (removed.isNotEmpty) await library.merge(removed: removed);
    if (wanted.isNotEmpty) await send(wantFrame, {'ids': wanted});
    final behind = mine.entries.any((entry) => (theirs[entry.key]?.at ?? -1) < entry.value.at);
    if (behind && body['r'] != true) await announce(reply: true);
  }

  Future<void> _onWant(Map<String, dynamic> body) async {
    final ids = body['ids'];
    if (ids is! List || ids.length > StickerLibrary.maxStickers) return;
    final stickers = await library.byIds(ids.whereType<String>());
    var batch = <Map<String, dynamic>>[];
    var bytes = 0;
    for (final sticker in stickers) {
      final json = sticker.toJson();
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
    if (items is! List || items.length > StickerLibrary.maxStickers) return;
    final stickers = [for (final item in items) ?SavedSticker.fromJson(item)];
    final added = await library.merge(stickers: stickers);
    for (final sticker in added) {
      unawaited(fetch(sticker.attachment).catchError((Object _) {}));
    }
  }

  Future<void> dispose() => _changes.cancel();
}
