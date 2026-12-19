import 'dart:async';
import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/file_io_stream.dart';
import '../../../core/files/temporary_file.dart';
import '../../../core/video/video_shrink.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../services/media_service.dart';
import '../services/photo_shrink.dart';
import '../services/video_probe.dart';
import 'chat_providers.dart';

enum OutgoingStage { preparing, compressing, sending, failed }

class OutgoingMedia {
  const OutgoingMedia({
    required this.id,
    required this.peerId,
    required this.name,
    required this.mime,
    this.thumbnail,
    this.stage = OutgoingStage.preparing,
    this.progress,
    this.error,
  });

  final String id;
  final String peerId;
  final String name;
  final String mime;
  final Uint8List? thumbnail;
  final OutgoingStage stage;
  final double? progress;
  final Object? error;

  bool get isImage => mime.startsWith('image/');

  bool get isVideo => mime.startsWith('video/');

  OutgoingMedia copyWith({Uint8List? thumbnail, OutgoingStage? stage, double? progress, Object? error}) => OutgoingMedia(
    id: id,
    peerId: peerId,
    name: name,
    mime: mime,
    thumbnail: thumbnail ?? this.thumbnail,
    stage: stage ?? this.stage,
    progress: progress,
    error: error,
  );
}

class _Job {
  _Job({
    required this.id,
    required this.peerId,
    required this.file,
    required this.document,
    required this.caption,
    required this.replyTo,
    required this.viewOnce,
    required this.quality,
  });

  final String id;
  final String peerId;
  final XFile file;
  final bool document;
  final String caption;
  final ReplyReference? replyTo;
  final bool viewOnce;
  final MediaQuality quality;
}

typedef OutgoingSender = Future<void> Function(String peerId, PreparedFile file, {String caption, ReplyReference? replyTo, bool viewOnce});

class OutgoingMediaController extends Notifier<Map<String, List<OutgoingMedia>>> {
  final Map<String, _Job> _jobs = {};
  Future<void> _prepared = Future.value();
  Future<void> _sent = Future.value();
  int _counter = 0;

  @override
  Map<String, List<OutgoingMedia>> build() => const {};

  @visibleForTesting
  OutgoingSender? sender;

  @visibleForTesting
  VideoShrink videoShrink = const VideoShrink();

  void send(
    String peerId,
    List<XFile> files, {
    bool document = false,
    String caption = '',
    ReplyReference? replyTo,
    bool viewOnce = false,
    MediaQuality quality = MediaQuality.compact,
  }) {
    final picked = files.take(10).toList();
    for (final (index, file) in picked.indexed) {
      final job = _Job(
        id: 'outgoing-${DateTime.now().microsecondsSinceEpoch}-${_counter++}',
        peerId: peerId,
        file: file,
        document: document,
        caption: index == picked.length - 1 ? caption : '',
        replyTo: index == 0 ? replyTo : null,
        viewOnce: viewOnce,
        quality: quality,
      );
      _jobs[job.id] = job;
      _put(OutgoingMedia(id: job.id, peerId: peerId, name: file.name, mime: PreparedFile.mimeOf(file.name)));
      _enqueue(job);
    }
  }

  void retry(String id) {
    final job = _jobs[id];
    final item = _find(id);
    if (job == null || item == null || item.stage != OutgoingStage.failed) return;
    _put(item.copyWith(stage: OutgoingStage.preparing));
    _enqueue(job);
  }

  void dismiss(String id) {
    final item = _find(id);
    if (item == null || item.stage != OutgoingStage.failed) return;
    _jobs.remove(id);
    _remove(id);
  }

  void _enqueue(_Job job) {
    String? temporary;
    final ready = _prepared.then((_) => _prepare(job, (path) => temporary = path));
    _prepared = ready.then((_) {}, onError: (Object _) {});
    _sent = _sent.then((_) => _deliver(job, ready, () => temporary));
  }

  OutgoingMedia? _find(String id) {
    for (final list in state.values) {
      for (final item in list) {
        if (item.id == id) return item;
      }
    }
    return null;
  }

  void _put(OutgoingMedia item) {
    final list = [...?state[item.peerId]];
    final index = list.indexWhere((existing) => existing.id == item.id);
    if (index < 0) {
      list.add(item);
    } else {
      list[index] = item;
    }
    state = {...state, item.peerId: list};
  }

  void _remove(String id) {
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (value.any((item) => item.id != id)) key: [...value.where((item) => item.id != id)],
    };
  }

  void _update(String id, OutgoingMedia Function(OutgoingMedia item) change) {
    final item = _find(id);
    if (item != null) _put(change(item));
  }

  Future<void> _deliver(_Job job, Future<PreparedFile> ready, String? Function() temporary) async {
    try {
      final prepared = await ready;
      _update(job.id, (item) => item.copyWith(stage: OutgoingStage.sending));
      final send = sender ?? ref.read(chatControllerProvider.notifier).sendFile;
      await send(job.peerId, prepared, caption: job.caption, replyTo: job.replyTo, viewOnce: job.viewOnce);
      _jobs.remove(job.id);
      _remove(job.id);
    } on Object catch (error) {
      _update(job.id, (item) => item.copyWith(stage: OutgoingStage.failed, error: error));
    } finally {
      final path = temporary();
      if (path != null) unawaited(deleteTemporary(path));
    }
  }

  Future<PreparedFile> _prepare(_Job job, void Function(String path) temporary) async {
    final file = job.file;
    final mime = PreparedFile.mimeOf(file.name);
    final path = kIsWeb ? '' : file.path;
    final onDisk = supportsDiskStreaming && path.isNotEmpty;
    if (mime.startsWith('video/') && onDisk && !job.document) {
      var source = path;
      if (job.quality == MediaQuality.compact) {
        final original = await VideoProbe(videoShrink).probe(path);
        if (original != null && original.preview.isNotEmpty) _update(job.id, (item) => item.copyWith(thumbnail: base64Decode(original.preview)));
        _update(job.id, (item) => item.copyWith(stage: OutgoingStage.compressing, progress: 0));
        final compact = await videoShrink.compress(path, onProgress: (value) => _update(job.id, (item) => item.copyWith(progress: value)));
        if (compact != null) {
          temporary(compact);
          source = compact;
        }
        _update(job.id, (item) => item.copyWith(stage: OutgoingStage.preparing));
      }
      _check(await getDiskFileLength(source), mime);
      final candidate = await PreparedFile.preparePath(source, file.name);
      final details = await VideoProbe(videoShrink).probe(source);
      if (details != null && details.preview.isNotEmpty) _update(job.id, (item) => item.copyWith(thumbnail: base64Decode(details.preview)));
      return details == null ? candidate : candidate.withVideo(details);
    }
    if (mime.startsWith('image/')) {
      _check(await file.length(), mime);
      final bytes = await file.readAsBytes();
      _update(job.id, (item) => item.copyWith(thumbnail: bytes));
      return PreparedFile.prepare(bytes, file.name, asImage: !job.document, quality: job.document ? MediaQuality.original : job.quality);
    }
    if (onDisk) {
      _check(await getDiskFileLength(path), mime);
      return PreparedFile.preparePath(path, file.name);
    }
    _check(await file.length(), mime);
    return PreparedFile.prepare(await file.readAsBytes(), file.name);
  }

  static void _check(int length, String mime) {
    if (length > Attachment.limitFor(mime)) throw const MediaException('ERR_FILE_TOO_LARGE');
  }
}

final outgoingMediaProvider = NotifierProvider<OutgoingMediaController, Map<String, List<OutgoingMedia>>>(OutgoingMediaController.new);
