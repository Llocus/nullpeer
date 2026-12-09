import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/crypto/aead.dart';
import '../../core/crypto/kdf.dart';
import '../../core/storage/json_store.dart';
import '../auth/providers/auth_providers.dart';
import '../chat/models/attachment.dart';
import '../chat/models/chat_message.dart';
import '../chat/models/message_content.dart';
import 'notes_sync.dart';
import 'saved_notes_store.dart';

class SavedNotesService {
  SavedNotesService(this._api, this._masterPrivateKey);

  final ApiClient _api;
  final String _masterPrivateKey;
  SecretKey? _key;

  Future<SecretKey> _secret() async => _key ??= await Hkdf(
    hmac: Hmac.sha256(),
    outputLength: 32,
  ).deriveKey(secretKey: SecretKey(base64Decode(_masterPrivateKey)), nonce: utf8.encode('nullpeer-saved-notes-v1'));

  Future<List<ChatMessage>> list(String userId) async {
    final data = await _api.get('/api/social/saved-notes');
    final key = await _secret();
    final notes = <ChatMessage>[];
    for (final item in (data as List? ?? const []).cast<Map<String, dynamic>>()) {
      final payload = item['payload'];
      if (payload is! Map || payload['ciphertext'] is! String) continue;
      try {
        final text = await Aead.openText(key, payload['ciphertext'] as String);
        Attachment? attachment;
        MessageContent? content;
        final extra = payload['content'];
        if (extra is String) {
          final decoded = jsonDecode(await Aead.openText(key, extra));
          if (decoded is Map) {
            attachment = decoded['a'] == null ? null : Attachment.fromJson(decoded['a']);
            content = decoded['c'] == null ? null : MessageContent.fromJson(decoded['c']);
            if ((decoded['a'] != null && attachment == null) || (decoded['c'] != null && content == null)) continue;
          }
        }
        notes.add(
          ChatMessage(
            id: item['id'] as String,
            text: text,
            sentAt: (item['created_at'] as num).toInt(),
            senderId: userId,
            attachment: attachment,
            content: content,
          ),
        );
      } on SecretBoxAuthenticationError {
        continue;
      } on FormatException {
        continue;
      }
    }
    return notes;
  }

  Future<void> clear() => _api.delete('/api/social/saved-notes');
}

class SavedNotesState {
  const SavedNotesState({this.notes = const [], this.loading = false});

  final List<ChatMessage> notes;
  final bool loading;
}

final savedNotesStoreProvider = Provider<JsonStore?>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  return userId == null ? null : EncryptedJsonStore('saved_notes', userId);
});

class SavedNotesController extends Notifier<SavedNotesState> {
  SavedNotesService? _service;
  SavedNotesStore? _store;
  NotesSync? _sync;
  String _userId = '';
  Future<void>? _loading;
  bool _loaded = false;

  SavedNotesStore? get store => _store;

  set sync(NotesSync? value) => _sync = value;

  @override
  SavedNotesState build() {
    final session = ref.watch(authControllerProvider.select((auth) => auth.session));
    final backing = ref.watch(savedNotesStoreProvider);
    _loaded = false;
    _loading = null;
    _sync = null;
    if (session == null || backing == null) {
      _service = null;
      _store = null;
      return const SavedNotesState();
    }
    _userId = session.userId;
    _service = SavedNotesService(ref.read(apiClientProvider), session.masterPrivateKey);
    final store = _store = SavedNotesStore(backing);
    final subscription = store.changes.listen((_) => unawaited(_refresh(store)));
    ref.onDispose(() {
      unawaited(subscription.cancel());
      unawaited(store.close());
    });
    Future.microtask(load);
    return const SavedNotesState(loading: true);
  }

  Future<void> load() => _loading ??= _fetch().whenComplete(() => _loading = null);

  Future<void> _refresh(SavedNotesStore store) async {
    final notes = await store.all();
    if (_store == store) state = SavedNotesState(notes: notes);
  }

  Future<void> _fetch() async {
    final store = _store;
    final service = _service;
    if (store == null || service == null) return;
    await _refresh(store);
    if (await store.migrated()) {
      _loaded = true;
      return;
    }
    try {
      final remote = await service.list(_userId);
      await store.merge(notes: remote);
      await service.clear();
      await store.markMigrated();
      _loaded = true;
    } on ApiException {
      return;
    }
  }

  Future<Set<String>?> referencedBlobs() async {
    if (_store == null) return null;
    await (_loading ?? (_loaded ? Future<void>.value() : load()));
    return _loaded ? blobIds : null;
  }

  Future<void> add(String text, {Attachment? attachment, MessageContent? content}) async {
    final trimmed = text.trim();
    final store = _store;
    if ((trimmed.isEmpty && attachment == null && content == null) || store == null) return;
    final note = ChatMessage(
      id: Kdf.randomBytes(12).map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      text: trimmed,
      sentAt: DateTime.now().millisecondsSinceEpoch,
      senderId: _userId,
      attachment: attachment,
      content: content,
    );
    await store.add(note);
    await _sync?.added(note);
  }

  Set<String> get blobIds => {
    for (final note in state.notes)
      if (note.attachment != null) note.attachment!.blobId,
  };

  Future<void> delete(String id) async {
    final at = await _store?.remove(id);
    if (at != null) await _sync?.removed(id, at);
  }
}

final savedNotesProvider = NotifierProvider<SavedNotesController, SavedNotesState>(SavedNotesController.new);
