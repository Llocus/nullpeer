import 'dart:async';
import 'dart:convert';

import '../chat/models/chat_message.dart';
import 'saved_notes_store.dart';

typedef NotesSend = Future<bool> Function(String type, Map<String, dynamic> body);

class NotesSync {
  NotesSync({required this.userId, required this.store, required this.send});

  final String userId;
  final SavedNotesStore store;
  final NotesSend send;

  static const digestFrame = 'note_digest';
  static const wantFrame = 'note_want';
  static const itemsFrame = 'note_items';
  static const removedFrame = 'note_removed';
  static const frames = [digestFrame, wantFrame, itemsFrame, removedFrame];
  static const digestChunk = 1500;
  static const maxBatchBytes = 100 << 10;

  Future<void> announce() async {
    final entries = (await store.versions()).entries.toList();
    for (var start = 0; start < entries.length; start += digestChunk) {
      final chunk = entries.skip(start).take(digestChunk);
      await send(digestFrame, {
        'v': {for (final entry in chunk) entry.key: entry.value.removed ? -entry.value.at : entry.value.at},
      });
    }
  }

  void peerReady(String user) {
    if (user == userId) unawaited(announce());
  }

  Future<void> added(ChatMessage note) => _sendItems([note]);

  Future<void> removed(String id, int at) => send(removedFrame, {
    'v': {id: at},
  });

  Future<void> onFrame(String sender, String type, Map<String, dynamic> body) async {
    if (sender != userId) return;
    switch (type) {
      case digestFrame:
        await _onDigest(body);
      case wantFrame:
        await _onWant(body);
      case itemsFrame:
        await _onItems(body);
      case removedFrame:
        await _onRemoved(body);
    }
  }

  Map<String, int>? _versions(Object? raw) {
    if (raw is! Map || raw.length > digestChunk) return null;
    return {
      for (final entry in raw.entries)
        if (entry.key is String && SavedNotesStore.validId(entry.key as String) && entry.value is int && entry.value != 0)
          entry.key as String: entry.value as int,
    };
  }

  Future<void> _onDigest(Map<String, dynamic> body) async {
    final theirs = _versions(body['v']);
    if (theirs == null) return;
    final mine = await store.versions();
    final removed = <String, int>{};
    final wanted = <String>[];
    for (final entry in theirs.entries) {
      final local = mine[entry.key];
      if (entry.value < 0) {
        if (local == null || !local.removed) removed[entry.key] = -entry.value;
      } else if (local == null) {
        wanted.add(entry.key);
      }
    }
    if (removed.isNotEmpty) await store.merge(removed: removed);
    if (wanted.isNotEmpty) await send(wantFrame, {'ids': wanted});
  }

  Future<void> _onWant(Map<String, dynamic> body) async {
    final ids = body['ids'];
    if (ids is! List || ids.length > digestChunk) return;
    await _sendItems(await store.byIds(ids.whereType<String>()));
  }

  Future<void> _sendItems(List<ChatMessage> notes) async {
    var batch = <Map<String, dynamic>>[];
    var bytes = 0;
    for (final note in notes) {
      final json = note.toJson();
      final size = jsonEncode(json).length;
      if (size > maxBatchBytes) continue;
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
    if (items is! List || items.length > digestChunk) return;
    final notes = [
      for (final item in items)
        if (item is Map<String, dynamic>)
          if (ChatMessage.fromJson(item) case final note? when note.senderId == userId && !note.viewOnce) note,
    ];
    if (notes.isNotEmpty) await store.merge(notes: notes);
  }

  Future<void> _onRemoved(Map<String, dynamic> body) async {
    final removed = _versions(body['v']);
    if (removed == null || removed.isEmpty) return;
    await store.merge(removed: {for (final entry in removed.entries) entry.key: entry.value.abs()});
  }
}
