import 'dart:async';

import '../../core/storage/json_store.dart';
import '../chat/models/chat_message.dart';

typedef NoteVersion = ({int at, bool removed});

class SavedNotesStore {
  SavedNotesStore(this._store);

  final JsonStore _store;
  final Map<String, ChatMessage> _notes = {};
  final Map<String, int> _removed = {};
  final _changes = StreamController<void>.broadcast();
  Future<void> _queue = Future.value();
  Future<void>? _loaded;
  bool _migrated = false;

  static const maxNotes = 20000;
  static const maxRemoved = 20000;
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  static bool validId(String id) => _idPattern.hasMatch(id);

  Stream<void> get changes => _changes.stream;

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _queue.then((_) => (_loaded ??= _read())).then((_) => task());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _read() async {
    final data = await _store.load();
    final notes = data['notes'];
    if (notes is List) {
      for (final item in notes) {
        if (item is Map<String, dynamic>) {
          if (ChatMessage.fromJson(item) case final note? when validId(note.id)) _notes[note.id] = note;
        }
      }
    }
    final removed = data['removed'];
    if (removed is Map) {
      for (final entry in removed.entries) {
        if (entry.key is String && entry.value is int) _removed[entry.key as String] = entry.value as int;
      }
    }
    _migrated = data['migrated'] == true;
  }

  Future<void> _write() => _store.save({
    'notes': [for (final note in _notes.values) note.toJson()],
    'removed': _removed,
    'migrated': _migrated,
  });

  void _trimRemoved() {
    if (_removed.length <= maxRemoved) return;
    final oldest = _removed.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final entry in oldest.take(_removed.length - maxRemoved)) {
      _removed.remove(entry.key);
    }
  }

  Future<List<ChatMessage>> all() => _serial(() async => _notes.values.toList()..sort((a, b) => a.sentAt.compareTo(b.sentAt)));

  Future<bool> migrated() => _serial(() async => _migrated);

  Future<void> markMigrated() => _serial(() async {
    _migrated = true;
    await _write();
  });

  Future<Map<String, NoteVersion>> versions() => _serial(
    () async => {
      for (final note in _notes.values) note.id: (at: note.sentAt, removed: false),
      for (final entry in _removed.entries) entry.key: (at: entry.value, removed: true),
    },
  );

  Future<List<ChatMessage>> byIds(Iterable<String> ids) => _serial(() async => [for (final id in ids) ?_notes[id]]);

  Future<void> add(ChatMessage note) => _serial(() async {
    if (!validId(note.id) || _removed.containsKey(note.id) || _notes.length >= maxNotes) return;
    _notes[note.id] = note;
    await _write();
    _changes.add(null);
  });

  Future<int?> remove(String id, {DateTime? now}) => _serial(() async {
    if (_notes.remove(id) == null) return null;
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    _removed[id] = at;
    _trimRemoved();
    await _write();
    _changes.add(null);
    return at;
  });

  Future<List<ChatMessage>> merge({Iterable<ChatMessage> notes = const [], Map<String, int> removed = const {}}) => _serial(() async {
    var changed = false;
    for (final entry in removed.entries) {
      if (!validId(entry.key)) continue;
      changed = _notes.remove(entry.key) != null || changed;
      if ((_removed[entry.key] ?? 0) < entry.value) {
        _removed[entry.key] = entry.value;
        changed = true;
      }
    }
    final added = <ChatMessage>[];
    for (final note in notes) {
      if (!validId(note.id) || _removed.containsKey(note.id) || _notes.containsKey(note.id) || _notes.length >= maxNotes) continue;
      _notes[note.id] = note;
      added.add(note);
    }
    if (!changed && added.isEmpty) return added;
    _trimRemoved();
    await _write();
    _changes.add(null);
    return added;
  });

  Future<void> close() async {
    await _changes.close();
  }
}
