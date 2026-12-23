import 'dart:async';
import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/phone_gallery.dart';
import '../../../core/files/file_io_stream.dart';
import '../../../core/files/temporary_file.dart';
import '../../../core/storage/json_store.dart';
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
    required this.name,
    required this.document,
    required this.caption,
    required this.replyTo,
    required this.viewOnce,
    required this.quality,
    this.resumed = 0,
  });

  static _Job? fromJson(Object? json) {
    if (json is! Map) return null;
    final {'id': id, 'peer': peer, 'path': path, 'name': name, 'document': document, 'caption': caption, 'once': once, 'quality': quality, 'resumed': resumed} =
        {'id': null, 'peer': null, 'path': null, 'name': null, 'document': null, 'caption': null, 'once': null, 'quality': null, 'resumed': null, ...json};
    if (id is! String || peer is! String || path is! String || name is! String || document is! bool) return null;
    if (caption is! String || once is! bool || quality is! String || resumed is! int) return null;
    return _Job(
      id: id,
      peerId: peer,
      file: XFile(path, name: name),
      name: name,
      document: document,
      caption: caption,
      replyTo: ReplyReference.fromJson(json['reply']),
      viewOnce: once,
      quality: MediaQuality.fromString(quality),
      resumed: resumed,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'peer': peerId,
    'path': file.path,
    'name': name,
    'document': document,
    'caption': caption,
    'reply': ?replyTo?.toJson(),
    'once': viewOnce,
    'quality': quality.name,
    'resumed': resumed,
  };

  final String id;
  final String peerId;
  final XFile file;
  final String name;
  final bool document;
  final String caption;
  final ReplyReference? replyTo;
  final bool viewOnce;
  final MediaQuality quality;
  int resumed;
}

class _Warm {
  Future<String?>? video;
  Future<(Uint8List, PreparedFile)>? photo;
  final Completer<void> cancel = Completer<void>();
  double progress = 0;
  void Function(double progress)? listener;

  void drop() {
    if (!cancel.isCompleted) cancel.complete();
    video?.then((path) {
      if (path != null) unawaited(deleteTemporary(path));
    }, onError: (Object _) {}).ignore();
  }
}

typedef OutgoingSender = Future<void> Function(String peerId, PreparedFile file, {String caption, ReplyReference? replyTo, bool viewOnce});

class OutgoingMediaController extends Notifier<Map<String, List<OutgoingMedia>>> {
  final Map<String, _Job> _jobs = {};
  Future<void> _sent = Future.value();
  Future<void> _videoLane = Future.value();
  final Map<String, _Warm> _warm = {};
  final List<Completer<void>> _photoWaiters = [];
  int _photoSlots = photoParallelism;

  static const photoParallelism = 3;
  int _counter = 0;

  @override
  Map<String, List<OutgoingMedia>> build() => const {};

  JsonStore? _store;
  String? _owner;
  Future<void> _saving = Future.value();
  static const maxResumes = 1;

  Future<void> resume(String owner, JsonStore store) async {
    if (_owner != null && _owner != owner) {
      _jobs.clear();
      state = const {};
    }
    _owner = owner;
    _store = store;
    if (kIsWeb) return;
    final List<_Job> jobs;
    try {
      await _saving;
      final saved = (await store.load())['jobs'];
      jobs = [
        if (saved is List)
          for (final item in saved) ?_Job.fromJson(item),
      ];
    } on Exception {
      return;
    }
    if (_owner != owner) return;
    final waiting = [
      for (final job in jobs)
        if (!_jobs.containsKey(job.id)) job,
    ];
    for (final job in waiting) {
      _jobs[job.id] = job;
      final again = job.resumed < maxResumes;
      _put(
        OutgoingMedia(
          id: job.id,
          peerId: job.peerId,
          name: job.name,
          mime: PreparedFile.mimeOf(job.name),
          stage: again ? OutgoingStage.preparing : OutgoingStage.failed,
          error: again ? null : const MediaException('ERR_SEND_INTERRUPTED'),
        ),
      );
      if (again) job.resumed++;
    }
    await _persist();
    for (final job in waiting) {
      if (_find(job.id)?.stage == OutgoingStage.preparing) _enqueue(job);
    }
  }

  Future<void> _persist() {
    final store = _store;
    if (store == null || kIsWeb) return Future.value();
    final jobs = [
      for (final job in _jobs.values)
        if (job.file.path.isNotEmpty) job.toJson(),
    ];
    return _saving = _saving.then((_) => store.save({'jobs': jobs})).then((_) {}, onError: (Object _) {});
  }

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
    for (final (index, file) in files.indexed) {
      final job = _Job(
        id: 'outgoing-${DateTime.now().microsecondsSinceEpoch}-${_counter++}',
        peerId: peerId,
        file: file,
        name: file.name,
        document: document,
        caption: index == files.length - 1 ? caption : '',
        replyTo: index == 0 ? replyTo : null,
        viewOnce: viewOnce,
        quality: quality,
      );
      _jobs[job.id] = job;
      _put(OutgoingMedia(id: job.id, peerId: peerId, name: file.name, mime: PreparedFile.mimeOf(file.name)));
      _enqueue(job);
    }
    unawaited(_persist());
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
    unawaited(_persist());
  }

  void warm(XFile file, {MediaQuality quality = MediaQuality.compact}) {
    final path = kIsWeb ? '' : file.path;
    if (path.isEmpty) return;
    final key = _warmKey(path, quality);
    if (_warm.containsKey(key)) return;
    final mime = PreparedFile.mimeOf(file.name);
    final entry = _Warm();
    if (mime.startsWith('video/')) {
      if (quality != MediaQuality.compact || !supportsDiskStreaming) return;
      entry.video = _compress(
        path,
        cancel: entry.cancel.future,
        onProgress: (value) {
          entry.progress = value;
          entry.listener?.call(value);
        },
      );
      entry.video!.ignore();
    } else if (mime.startsWith('image/')) {
      entry.photo = _photo(file, quality);
      entry.photo!.ignore();
    } else {
      return;
    }
    _warm[key] = entry;
  }

  void keepWarm(Iterable<String> paths, {MediaQuality quality = MediaQuality.compact}) {
    final keep = {for (final path in paths) _warmKey(path, quality)};
    _warm.removeWhere((key, entry) {
      if (keep.contains(key)) return false;
      entry.drop();
      return true;
    });
  }

  static String _warmKey(String path, MediaQuality quality) => '${quality.name}|$path';

  _Warm? _takeWarm(String path, MediaQuality quality) => path.isEmpty ? null : _warm.remove(_warmKey(path, quality));

  Future<String?> _compress(String path, {Future<void>? cancel, void Function(double progress)? onProgress}) {
    var cancelled = false;
    unawaited(cancel?.then((_) => cancelled = true));
    final work = _videoLane.then((_) => cancelled ? null : videoShrink.compress(path, onProgress: onProgress, cancel: cancel));
    _videoLane = work.then((_) {}, onError: (Object _) {});
    return work;
  }

  Future<(Uint8List, PreparedFile)> _photo(XFile file, MediaQuality quality) async {
    if (_photoSlots > 0) {
      _photoSlots--;
    } else {
      final waiter = Completer<void>();
      _photoWaiters.add(waiter);
      await waiter.future;
    }
    try {
      final bytes = await file.readAsBytes();
      return (bytes, await PreparedFile.prepare(bytes, file.name, asImage: true, quality: quality));
    } finally {
      if (_photoWaiters.isEmpty) {
        _photoSlots++;
      } else {
        _photoWaiters.removeAt(0).complete();
      }
    }
  }

  void _enqueue(_Job job) {
    String? temporary;
    final ready = _prepare(job, (path) => temporary = path);
    ready.ignore();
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
      if (!_jobs.containsKey(job.id)) return;
      _update(job.id, (item) => item.copyWith(stage: OutgoingStage.sending));
      final send = sender ?? ref.read(chatControllerProvider.notifier).sendFile;
      await send(job.peerId, prepared, caption: job.caption, replyTo: job.replyTo, viewOnce: job.viewOnce);
      _jobs.remove(job.id);
      _remove(job.id);
      unawaited(_persist());
      await _keepCaptured(job);
    } on Object catch (error) {
      _update(job.id, (item) => item.copyWith(stage: OutgoingStage.failed, error: error));
    } finally {
      final path = temporary();
      if (path != null) unawaited(deleteTemporary(path));
    }
  }

  Future<void> _keepCaptured(_Job job) async {
    final path = kIsWeb ? '' : job.file.path;
    if (!PhoneGallery.takeCaptured(path) || job.viewOnce || !ref.read(chatControllerProvider.notifier).galleryAllowed(job.peerId)) return;
    final mime = PreparedFile.mimeOf(job.name);
    if (!PhoneGallery.accepts(mime)) return;
    final at = DateTime.now();
    await const PhoneGallery().save(path, name: PhoneGallery.nameFor('${at.millisecondsSinceEpoch}', mime, at), mime: mime, at: at);
  }

  Future<PreparedFile> _prepare(_Job job, void Function(String path) temporary) async {
    final file = job.file;
    final mime = PreparedFile.mimeOf(job.name);
    final path = kIsWeb ? '' : file.path;
    final onDisk = supportsDiskStreaming && path.isNotEmpty;
    if (mime.startsWith('video/') && onDisk && !job.document) {
      var source = path;
      if (job.quality == MediaQuality.compact) {
        final warmed = _takeWarm(path, job.quality);
        final original = await VideoProbe(videoShrink).probe(path);
        if (original != null && original.preview.isNotEmpty) _update(job.id, (item) => item.copyWith(thumbnail: base64Decode(original.preview)));
        _update(job.id, (item) => item.copyWith(stage: OutgoingStage.compressing, progress: 0));
        void progress(double value) => _update(job.id, (item) => item.copyWith(progress: value));
        final String? compact;
        if (warmed?.video case final pending?) {
          progress(warmed!.progress);
          warmed.listener = progress;
          compact = await pending;
        } else {
          compact = await _compress(path, onProgress: progress);
        }
        if (compact != null) {
          temporary(compact);
          source = compact;
        }
        _update(job.id, (item) => item.copyWith(stage: OutgoingStage.preparing));
      }
      _check(await getDiskFileLength(source));
      final candidate = await PreparedFile.preparePath(source, job.name);
      final details = await VideoProbe(videoShrink).probe(source);
      if (details != null && details.preview.isNotEmpty) _update(job.id, (item) => item.copyWith(thumbnail: base64Decode(details.preview)));
      return details == null ? candidate : candidate.withVideo(details);
    }
    if (mime.startsWith('image/')) {
      _check(await file.length());
      if (!job.document) {
        final warmed = await _takeWarm(path, job.quality)?.photo?.then<(Uint8List, PreparedFile)?>((value) => value, onError: (Object _) => null);
        final (bytes, prepared) = warmed ?? await _photo(file, job.quality);
        _update(job.id, (item) => item.copyWith(thumbnail: bytes));
        return prepared;
      }
      final bytes = await file.readAsBytes();
      _update(job.id, (item) => item.copyWith(thumbnail: bytes));
      return PreparedFile.prepare(bytes, job.name, asImage: false, quality: MediaQuality.original);
    }
    if (onDisk) {
      _check(await getDiskFileLength(path));
      return PreparedFile.preparePath(path, job.name);
    }
    _check(await file.length());
    return PreparedFile.prepare(await file.readAsBytes(), job.name);
  }

  static void _check(int length) {
    if (length > Attachment.limit) throw const MediaException('ERR_FILE_TOO_LARGE');
  }
}

final outgoingMediaProvider = NotifierProvider<OutgoingMediaController, Map<String, List<OutgoingMedia>>>(OutgoingMediaController.new);
