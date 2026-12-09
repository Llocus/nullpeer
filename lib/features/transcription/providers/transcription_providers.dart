import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/preferences/preferences_provider.dart';
import '../../../core/storage/json_store.dart';
import '../../auth/providers/auth_providers.dart';
import '../services/model_store.dart';
import '../services/transcriber.dart';
import '../services/wav_reader.dart';

final modelStoreProvider = Provider<ModelStore>((ref) => ModelStore());

class TranscriptionState {
  const TranscriptionState({this.installed = const {}, this.downloads = const {}, this.error = ''});

  final Set<String> installed;
  final Map<String, double> downloads;
  final String error;

  bool get supported => transcriberSupported;
}

class TranscriptionException implements Exception {
  const TranscriptionException(this.code);

  final String code;
}

class TranscriptionController extends Notifier<TranscriptionState> {
  final Map<String, ModelDownload> _active = {};

  @override
  TranscriptionState build() {
    if (transcriberSupported) unawaited(_refresh());
    ref.onDispose(() {
      for (final download in _active.values) {
        download.cancelled = true;
      }
    });
    return const TranscriptionState();
  }

  String get _userId => ref.read(authControllerProvider).session?.userId ?? '';

  Future<void> _refresh() async {
    final store = ref.read(modelStoreProvider);
    final installed = <String>{
      for (final model in transcriptionModels)
        if (await store.installed(model)) model.id,
    };
    state = TranscriptionState(installed: installed, downloads: state.downloads);
  }

  String get activeModel {
    final chosen = ref.read(appPreferencesProvider).transcriptionModel(_userId);
    return state.installed.contains(chosen) ? chosen : '';
  }

  bool get ready => transcriberSupported && activeModel.isNotEmpty;

  Future<void> download(String id) async {
    final model = transcriptionModel(id);
    if (model == null || _active.containsKey(id) || !transcriberSupported) return;
    final download = ModelDownload(model);
    _active[id] = download;
    final subscription = download.progress.listen(
      (fraction) => state = TranscriptionState(installed: state.installed, downloads: {...state.downloads, id: fraction}),
    );
    state = TranscriptionState(installed: state.installed, downloads: {...state.downloads, id: 0});
    var error = '';
    try {
      await ref.read(modelStoreProvider).download(download);
      if (ref.read(appPreferencesProvider).transcriptionModel(_userId).isEmpty) {
        await ref.read(appPreferencesProvider).setTranscriptionModel(_userId, id);
      }
    } on ModelDownloadException catch (failure) {
      error = failure.code == 'cancelled' ? '' : failure.code;
    } on Exception {
      error = 'network';
    } finally {
      await subscription.cancel();
      await download.close();
      _active.remove(id);
    }
    state = TranscriptionState(installed: state.installed, downloads: {...state.downloads}..remove(id), error: error);
    await _refresh();
  }

  void cancel(String id) => _active[id]?.cancelled = true;

  Future<void> remove(String id) async {
    final model = transcriptionModel(id);
    if (model == null) return;
    await ref.read(modelStoreProvider).remove(model);
    if (ref.read(appPreferencesProvider).transcriptionModel(_userId) == id) {
      await ref.read(appPreferencesProvider).setTranscriptionModel(_userId, '');
    }
    await _refresh();
  }

  Future<void> choose(String id) async {
    await ref.read(appPreferencesProvider).setTranscriptionModel(_userId, id);
    state = TranscriptionState(installed: state.installed, downloads: state.downloads);
  }

  Future<String> transcribe(Uint8List wav) async {
    final model = transcriptionModel(activeModel);
    if (model == null || !transcriberSupported) throw const TranscriptionException('no_model');
    final samples = wavToSamples(wav);
    if (samples == null || samples.isEmpty) throw const TranscriptionException('unreadable');
    final language = ref.read(appPreferencesProvider).transcriptionLanguage(_userId);
    final path = (await ref.read(modelStoreProvider).file(model)).path;
    try {
      return await transcribeSamples(modelPath: path, samples: samples, language: language);
    } on Object {
      throw const TranscriptionException('failed');
    }
  }
}

final transcriptionProvider = NotifierProvider<TranscriptionController, TranscriptionState>(TranscriptionController.new);

class TranscriptStore extends Notifier<Map<String, String>> {
  JsonStore? _store;

  @override
  Map<String, String> build() {
    final userId = ref.watch(authControllerProvider.select((auth) => auth.session?.userId));
    if (userId == null) return const {};
    final store = _store = EncryptedJsonStore('transcripts', userId);
    unawaited(() async {
      final data = await store.load();
      final items = data['items'];
      if (items is Map) {
        state = {
          for (final entry in items.entries)
            if (entry.key is String && entry.value is String) entry.key as String: entry.value as String,
        };
      }
    }());
    return const {};
  }

  Future<void> save(String blobId, String text) async {
    final next = {...state, blobId: text};
    if (next.length > 3000) next.remove(next.keys.first);
    state = next;
    await _store?.save({'items': next});
  }
}

final transcriptsProvider = NotifierProvider<TranscriptStore, Map<String, String>>(TranscriptStore.new);
