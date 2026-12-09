import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/i18n/translations.dart';

class TranscriptionModel {
  const TranscriptionModel({required this.id, required this.file, required this.sha256, required this.size});

  final String id;
  final String file;
  final String sha256;
  final int size;

  Uri get url => Uri.https('huggingface.co', '/ggerganov/whisper.cpp/resolve/main/$file');

  String get name => id == 'fast' ? tx(en: 'Fast', pt: 'Rápido', es: 'Rápido') : tx(en: 'Accurate', pt: 'Preciso', es: 'Preciso');

  String get description => id == 'fast'
      ? tx(
          en: 'Lighter. Good for short messages and clear voices.',
          pt: 'Mais leve. Bom para mensagens curtas e com voz clara.',
          es: 'Más ligero. Bueno para mensajes cortos y voz clara.',
        )
      : tx(
          en: 'More accurate, but heavier: uses more battery and takes longer.',
          pt: 'Mais preciso, mas pesado: gasta mais bateria e demora mais.',
          es: 'Más preciso, pero pesado: gasta más batería y tarda más.',
        );
}

const transcriptionModels = [
  TranscriptionModel(id: 'fast', file: 'ggml-base.bin', sha256: '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe', size: 147951465),
  TranscriptionModel(id: 'accurate', file: 'ggml-small.bin', sha256: '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b', size: 487601967),
];

TranscriptionModel? transcriptionModel(String id) => transcriptionModels.where((model) => model.id == id).firstOrNull;

const transcriptionLanguages = ['auto', 'pt', 'en', 'es', 'fr', 'de', 'it', 'nl', 'ru', 'ja', 'zh'];

class ModelDownloadException implements Exception {
  const ModelDownloadException(this.code);

  final String code;
}

class ModelDownload {
  ModelDownload(this.model);

  final TranscriptionModel model;
  int received = 0;
  bool cancelled = false;
  final _progress = StreamController<double>.broadcast();

  Stream<double> get progress => _progress.stream;

  double get fraction => model.size == 0 ? 0 : (received / model.size).clamp(0, 1);

  void _report() {
    if (!_progress.isClosed) _progress.add(fraction);
  }

  Future<void> close() => _progress.close();
}

class ModelStore {
  ModelStore({http.Client? client, Future<Directory> Function()? root}) : _client = client ?? http.Client(), _root = root ?? getApplicationSupportDirectory;

  final http.Client _client;
  final Future<Directory> Function() _root;

  Future<File> file(TranscriptionModel model) async {
    final directory = Directory(p.join((await _root()).path, 'transcription_models'));
    await directory.create(recursive: true);
    return File(p.join(directory.path, model.file));
  }

  Future<bool> installed(TranscriptionModel model) async {
    final target = await file(model);
    return await target.exists() && await target.length() == model.size;
  }

  Future<void> remove(TranscriptionModel model) async {
    final target = await file(model);
    if (await target.exists()) await target.delete();
  }

  Future<void> download(ModelDownload download) async {
    final model = download.model;
    final target = await file(model);
    final partial = File('${target.path}.part');
    final response = await _client.send(http.Request('GET', model.url));
    if (response.statusCode != 200) throw ModelDownloadException('http_${response.statusCode}');
    final sink = partial.openWrite();
    final digest = AccumulatorSink<Digest>();
    final hasher = sha256.startChunkedConversion(digest);
    try {
      try {
        await for (final chunk in response.stream) {
          if (download.cancelled) throw const ModelDownloadException('cancelled');
          download.received += chunk.length;
          if (download.received > model.size) throw const ModelDownloadException('size');
          hasher.add(chunk);
          sink.add(chunk);
          download._report();
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      if (download.received != model.size || digest.events.single.toString() != model.sha256) throw const ModelDownloadException('integrity');
    } on Object {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
    await partial.rename(target.path);
  }
}

class AccumulatorSink<T> implements Sink<T> {
  final events = <T>[];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}
