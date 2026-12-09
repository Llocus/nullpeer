import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/json_store.dart';
import '../../auth/providers/auth_providers.dart';
import '../../chat/models/attachment.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/services/media_service.dart';
import '../models/library_item.dart';

final libraryStoreProvider = Provider<JsonStore?>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  return userId == null ? null : EncryptedJsonStore('library', userId);
});

class LibraryNotesController extends Notifier<Map<String, MediaNotes>> {
  static const maxEntries = 5000;

  @override
  Map<String, MediaNotes> build() {
    final store = ref.watch(libraryStoreProvider);
    if (store != null) unawaited(_load(store));
    return const {};
  }

  Future<void> _load(JsonStore store) async {
    final data = await store.load();
    final notes = data['notes'];
    if (notes is! Map) return;
    state = {
      for (final entry in notes.entries)
        if (entry.key is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(entry.key as String)) entry.key as String: MediaNotes.fromJson(entry.value),
    };
  }

  Future<void> save(String blobId, MediaNotes notes) async {
    final next = {...state};
    if (notes.empty) {
      next.remove(blobId);
    } else if (next.length < maxEntries || next.containsKey(blobId)) {
      next[blobId] = notes;
    }
    state = next;
    await ref.read(libraryStoreProvider)?.save({
      'notes': {for (final entry in next.entries) entry.key: entry.value.toJson()},
    });
  }
}

final libraryNotesProvider = NotifierProvider<LibraryNotesController, Map<String, MediaNotes>>(LibraryNotesController.new);

final storedBlobsProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  final media = ref.watch(mediaServiceProvider);
  final subscription = media.downloadChanges.listen((_) => ref.invalidateSelf());
  ref.onDispose(subscription.cancel);
  return media.vault.ids();
});

final libraryItemsProvider = Provider.autoDispose<List<LibraryItem>>((ref) {
  final conversations = ref.watch(chatControllerProvider.select((chat) => chat.conversations));
  final notes = ref.watch(libraryNotesProvider);
  final stored = ref.watch(storedBlobsProvider).value ?? const <String>{};
  return collectLibrary(conversations, notes, stored);
});

class DownloadsController extends Notifier<List<DownloadEntry>> {
  @override
  List<DownloadEntry> build() {
    final media = ref.watch(mediaServiceProvider);
    final subscription = media.downloadChanges.listen((_) => state = media.downloads);
    ref.onDispose(subscription.cancel);
    return media.downloads;
  }

  MediaService get _media => ref.read(mediaServiceProvider);

  void cancel(String blobId) => _media.cancelDownload(blobId);

  Future<void> retry(String blobId) => _media.retryDownload(blobId);

  void clearFinished() => _media.clearFinishedDownloads();

  Future<void> forget(Attachment attachment) async {
    await _media.release(attachment);
    ref.invalidate(storedBlobsProvider);
  }
}

final downloadsProvider = NotifierProvider<DownloadsController, List<DownloadEntry>>(DownloadsController.new);
