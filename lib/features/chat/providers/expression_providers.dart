import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_providers.dart';
import '../models/attachment.dart';
import '../services/gif_service.dart';
import '../services/folder_stickers.dart';
import '../services/sticker_library.dart';
import '../services/whatsapp_mirror.dart';
import 'chat_providers.dart';

final gifServiceProvider = Provider<GifService>((ref) => GifService(ref.watch(apiClientProvider)));

final stickerLibraryProvider = Provider<StickerLibrary?>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  if (userId == null) return null;
  final library = StickerLibrary(userId);
  ref.onDispose(library.close);
  return library;
});

final savedStickersProvider = AsyncNotifierProvider<SavedStickers, List<SavedSticker>>(SavedStickers.new);

class SavedStickers extends AsyncNotifier<List<SavedSticker>> {
  StickerLibrary get _library => ref.read(stickerLibraryProvider) ?? (throw const StickerFailure('ERR_UNAUTHORIZED'));

  @override
  Future<List<SavedSticker>> build() async {
    final library = ref.watch(stickerLibraryProvider);
    if (library == null) return const [];
    final remote = library.remoteChanges.listen((_) async => state = AsyncData(await library.load()));
    ref.onDispose(remote.cancel);
    return library.load();
  }

  Future<SavedSticker> create(Uint8List bytes, {String words = ''}) async {
    final prepared = await StickerLibrary.prepare(bytes);
    final attachment = await ref.read(mediaServiceProvider).upload(prepared);
    final sticker = await _library.add(attachment, words: words);
    state = AsyncData(await _library.load());
    return sticker;
  }

  Future<({int added, int failed, bool full})> createMany(List<Uint8List> items, {String words = '', void Function(int done)? onProgress}) async {
    var added = 0;
    var failed = 0;
    for (final (index, bytes) in items.indexed) {
      try {
        final prepared = await StickerLibrary.prepare(bytes);
        final attachment = await ref.read(mediaServiceProvider).upload(prepared);
        await _library.add(attachment, words: words);
        added++;
      } on StickerFailure catch (error) {
        if (error.code == 'ERR_STICKER_LIMIT') {
          state = AsyncData(await _library.load());
          return (added: added, failed: failed + items.length - index, full: true);
        }
        failed++;
      } on Exception {
        failed++;
      }
      onProgress?.call(index + 1);
    }
    state = AsyncData(await _library.load());
    return (added: added, failed: failed, full: false);
  }

  Future<SavedSticker> save(Attachment attachment, List<String> holders) async {
    await ref.read(mediaServiceProvider).download(attachment, holders: holders);
    final sticker = await _library.add(attachment);
    state = AsyncData(await _library.load());
    return sticker;
  }

  Future<void> setWords(String id, String words) async {
    await _library.setWords(id, words);
    state = AsyncData(await _library.load());
  }

  Future<void> remove(String id) async {
    final removed = await _library.remove(id);
    state = AsyncData(await _library.load());
    if (removed != null && !ref.read(chatControllerProvider.notifier).references(removed.id)) {
      await ref.read(mediaServiceProvider).release(removed.attachment);
    }
  }
}

final folderStickersProvider = Provider<FolderStickers>((ref) => FolderStickers());

final stickerFolderProvider = AsyncNotifierProvider<StickerFolder, String?>(StickerFolder.new);

class StickerFolder extends AsyncNotifier<String?> {
  @override
  Future<String?> build() => ref.watch(folderStickersProvider).folder();

  Future<void> choose() async {
    final chosen = await ref.read(folderStickersProvider).choose();
    if (chosen == null) return;
    state = AsyncData(chosen);
    unawaited(ref.read(whatsAppMirrorProvider)?.refresh());
  }

  Future<void> forget() async {
    await ref.read(folderStickersProvider).forget();
    state = const AsyncData(null);
  }
}

final folderStickerListProvider = FutureProvider.autoDispose<List<FolderSticker>>((ref) async {
  final folder = await ref.watch(stickerFolderProvider.future);
  if (folder == null) return const [];
  final stickers = await ref.read(folderStickersProvider).list(folder);
  unawaited(ref.read(whatsAppMirrorProvider)?.refresh());
  return stickers;
});

final whatsAppMirrorProvider = Provider<WhatsAppMirror?>((ref) {
  final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
  if (userId == null) return null;
  final mirror = WhatsAppMirror(userId);
  ref.onDispose(mirror.close);
  return mirror;
});

final mirroredStickersProvider = StreamProvider.autoDispose<List<MirroredSticker>>((ref) async* {
  final mirror = ref.watch(whatsAppMirrorProvider);
  if (mirror == null) {
    yield const [];
    return;
  }
  yield await mirror.mirrored();
  await for (final _ in mirror.changes) {
    yield await mirror.mirrored();
  }
});
