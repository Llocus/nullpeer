import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../../core/crypto/aead.dart';
import '../../../core/crypto/kdf.dart';
import '../../../core/crypto/segmented_media.dart';
import '../../../core/platform/network_cost.dart';
import '../../../core/files/file_io_stream.dart';
import '../../../core/storage/blob_store.dart';
import '../../../core/storage/media_vault.dart';
import '../../media/services/download_policy.dart';
import '../../media/services/transfer_profile.dart';
import 'video_metadata.dart';
import 'video_probe.dart';
import '../models/attachment.dart';
import 'blob_exchange.dart';
import 'image_depth.dart';
import 'photo_shrink.dart';

class PreparedFile {
  const PreparedFile({
    required this.bytes,
    required this.name,
    required this.mime,
    required this.kind,
    this.width = 0,
    this.height = 0,
    this.preview = '',
    this.durationMs = 0,
    this.waveform = '',
    this.transcript = '',
    this.filePath,
    this.fileLength,
    this.patches = const [],
  });

  final Uint8List bytes;
  final String name;
  final String mime;
  final AttachmentKind kind;
  final int width;
  final int height;
  final String preview;
  final int durationMs;
  final String waveform;
  final String transcript;
  final String? filePath;
  final int? fileLength;
  final List<BytePatch> patches;

  int get length => fileLength ?? bytes.length;

  Future<Uint8List> readSegment(int offset, int length) async {
    final path = filePath;
    if (path != null && supportsDiskStreaming) {
      final chunk = await readDiskFileSegment(path, offset, length);
      VideoMetadata.apply(chunk, offset, patches);
      return chunk;
    }
    return Uint8List.sublistView(bytes, offset, offset + length);
  }

  PreparedFile withTranscript(String value) => PreparedFile(
    bytes: bytes,
    name: name,
    mime: mime,
    kind: kind,
    width: width,
    height: height,
    preview: preview,
    durationMs: durationMs,
    waveform: waveform,
    transcript: value.length > Attachment.maxTranscriptLength ? value.substring(0, Attachment.maxTranscriptLength) : value,
    filePath: filePath,
    fileLength: fileLength,
    patches: patches,
  );

  bool get isVideo => mime.startsWith('video/');

  PreparedFile withVideo(VideoDetails details) => PreparedFile(
    bytes: bytes,
    name: name,
    mime: mime,
    kind: kind,
    width: details.width,
    height: details.height,
    preview: details.preview,
    durationMs: details.durationMs,
    waveform: waveform,
    transcript: transcript,
    filePath: filePath,
    fileLength: fileLength,
    patches: patches,
  );

  static const _mimeTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'heic': 'image/heic',
    'heif': 'image/heif',
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'md': 'text/markdown',
    'csv': 'text/csv',
    'json': 'application/json',
    'zip': 'application/zip',
    'rar': 'application/vnd.rar',
    '7z': 'application/x-7z-compressed',
    'mp3': 'audio/mpeg',
    'ogg': 'audio/ogg',
    'wav': 'audio/wav',
    'm4a': 'audio/mp4',
    'mp4': 'video/mp4',
    'webm': 'video/webm',
    'mov': 'video/quicktime',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'apk': 'application/vnd.android.package-archive',
  };

  static String mimeOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? 'application/octet-stream' : _mimeTypes[name.substring(dot + 1).toLowerCase()] ?? 'application/octet-stream';
  }

  static const _reencoded = {'image/jpeg', 'image/png', 'image/webp', 'image/bmp', 'image/heic', 'image/heif'};
  static const maxImageSide = 2560;
  static const previewSide = PhotoShrink.previewSide;

  static Future<PreparedFile> prepare(Uint8List bytes, String name, {bool asImage = false, MediaQuality quality = MediaQuality.compact}) async {
    final safe = Attachment.safeName(name);
    final mime = mimeOf(safe);
    if (isGif(bytes)) {
      final (width, height, preview) = await compute(_processGif, bytes);
      return PreparedFile(
        bytes: bytes,
        name: _withExtension('photo', 'image/gif'),
        mime: 'image/gif',
        kind: AttachmentKind.image,
        width: width,
        height: height,
        preview: preview,
      );
    }
    if ((asImage || mime.startsWith('image/')) && (_reencoded.contains(mime) || mime == 'image/gif')) {
      final shrunk = await PhotoShrink.shrink(bytes, quality: quality);
      if (shrunk != null) {
        return PreparedFile(
          bytes: shrunk.bytes,
          name: _withExtension('photo', shrunk.mime),
          mime: shrunk.mime,
          kind: AttachmentKind.image,
          width: shrunk.width,
          height: shrunk.height,
          preview: shrunk.preview,
        );
      }
      final image = await compute(_processImage, (bytes, mime));
      if (image != null) {
        return PreparedFile(
          bytes: image.$1,
          name: _withExtension('photo', image.$2),
          mime: image.$2,
          kind: AttachmentKind.image,
          width: image.$3,
          height: image.$4,
          preview: image.$5,
        );
      }
    }
    if (VideoMetadata.handles(mime)) {
      final patches = await VideoMetadata.scan(bytes.length, (offset, length) async => Uint8List.sublistView(bytes, offset, offset + length));
      return PreparedFile(bytes: VideoMetadata.scrub(bytes, patches), name: _neutralName(safe, mime), mime: mime, kind: AttachmentKind.file, patches: patches);
    }
    return PreparedFile(bytes: bytes, name: safe, mime: mime, kind: AttachmentKind.file);
  }

  static String _neutralName(String name, String mime) {
    if (!mime.startsWith('video/')) return name;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? 'video${name.substring(dot)}' : 'video';
  }

  static Future<PreparedFile> preparePath(String path, String name, {bool asImage = false, MediaQuality quality = MediaQuality.compact}) async {
    final safe = Attachment.safeName(name);
    final mime = mimeOf(safe);
    if ((asImage || mime.startsWith('image/')) && (_reencoded.contains(mime) || mime == 'image/gif')) {
      final length = await getDiskFileLength(path);
      final bytes = await readDiskFileSegment(path, 0, length);
      return prepare(bytes, name, asImage: asImage, quality: quality);
    }
    final length = await getDiskFileLength(path);
    final patches = VideoMetadata.handles(mime)
        ? await VideoMetadata.scan(length, (offset, size) => readDiskFileSegment(path, offset, size))
        : const <BytePatch>[];
    final shown = _neutralName(safe, mime);
    if (length > Attachment.streamThreshold && Attachment.shouldStream(mime, length)) {
      return PreparedFile(bytes: Uint8List(0), name: shown, mime: mime, kind: AttachmentKind.file, filePath: path, fileLength: length, patches: patches);
    }
    final bytes = VideoMetadata.scrub(await readDiskFileSegment(path, 0, length), patches);
    return PreparedFile(bytes: bytes, name: shown, mime: mime, kind: AttachmentKind.file, filePath: path, fileLength: length, patches: patches);
  }

  static String _withExtension(String name, String mime) {
    final extension = switch (mime) {
      'image/png' => 'png',
      'image/gif' => 'gif',
      _ => 'jpg',
    };
    final dot = name.lastIndexOf('.');
    return '${dot > 0 ? name.substring(0, dot) : name}.$extension';
  }

  static bool isGif(Uint8List bytes) =>
      bytes.length > 13 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61;

  static (int, int, String) _processGif(Uint8List bytes) {
    final width = bytes[6] | bytes[7] << 8;
    final height = bytes[8] | bytes[9] << 8;
    var preview = '';
    try {
      final decoder = img.GifDecoder();
      if (decoder.startDecode(bytes) != null) {
        final first = decoder.decodeFrame(0);
        if (first != null) {
          final small = img.copyResize(first, width: first.width >= first.height ? previewSide : null, height: first.height > first.width ? previewSide : null);
          preview = base64Encode(img.encodeJpg(small, quality: 60));
        }
      }
    } on Object {
      preview = '';
    }
    return (width, height, preview);
  }

  static (Uint8List, String, int, int, String)? _processImage((Uint8List, String) input) {
    final (bytes, _) = input;
    final raw = img.decodeImage(bytes);
    if (raw == null) return null;
    final decoded = img.bakeOrientation(raw);
    decoded.exif = img.ExifData();
    final small = img.copyResize(
      decoded,
      width: decoded.width >= decoded.height ? previewSide : null,
      height: decoded.height > decoded.width ? previewSide : null,
    );
    final preview = base64Encode(img.encodeJpg(small, quality: 60));
    final longest = decoded.width > decoded.height ? decoded.width : decoded.height;
    final scaled = longest > maxImageSide
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? maxImageSide : null,
            height: decoded.height > decoded.width ? maxImageSide : null,
            interpolation: img.Interpolation.average,
          )
        : decoded;
    final keepPng = decoded.hasAlpha;
    final encoded = keepPng ? img.encodePng(ImageDepth.narrow(scaled), level: 6) : img.encodeJpg(scaled, quality: 85);
    return (encoded, keepPng ? 'image/png' : 'image/jpeg', scaled.width, scaled.height, preview);
  }
}

class MediaException implements Exception {
  const MediaException(this.code);

  final String code;
}

enum DownloadState { downloading, done, failed, cancelled }

class DownloadEntry {
  DownloadEntry({required this.attachment, required this.holders, required this.startedAt});

  final Attachment attachment;
  final List<String> holders;
  final DateTime startedAt;
  DownloadState state = DownloadState.downloading;
  int received = 0;
  String error = '';

  double get progress => attachment.size <= 0 ? 0 : (received / attachment.size).clamp(0, 1);
}

class MediaService {
  MediaService(this.vault, {this.legacy, this.cacheLimit = 96 << 20});

  final MediaVault vault;
  final BlobStore? legacy;
  final int cacheLimit;
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  final Map<String, Future<Uint8List>> _inFlight = {};
  BlobExchange? _exchange;
  int _cached = 0;

  static final _aad = utf8.encode('nullpeer-media-v1');

  final LinkedHashMap<String, DownloadEntry> _downloads = LinkedHashMap();
  final _downloadChanges = StreamController<void>.broadcast();
  StreamSubscription<BlobProgress>? _progress;

  static const maxDownloadEntries = 200;

  void Function(Attachment attachment)? onArrived;
  final Set<String> _arrived = {};

  Stream<void> get downloadChanges => _downloadChanges.stream;

  List<DownloadEntry> get downloads => _downloads.values.toList().reversed.toList();

  double? progressOf(Attachment attachment) {
    final entry = _downloads[attachment.blobId];
    return entry == null || entry.state != DownloadState.downloading || entry.received <= 0 ? null : entry.progress;
  }

  void _downloadsChanged() {
    if (!_downloadChanges.isClosed) _downloadChanges.add(null);
  }

  void attach(BlobExchange? exchange) {
    _exchange = exchange;
    exchange?.level = _transferLevel;
    unawaited(_progress?.cancel());
    _progress = exchange?.progress.listen((event) {
      final entry = _downloads[event.blobId];
      if (entry == null || entry.state != DownloadState.downloading) return;
      entry.received = event.received;
      _downloadsChanged();
    });
  }

  void cancelDownload(String blobId) {
    final entry = _downloads[blobId];
    if (entry == null || entry.state != DownloadState.downloading) return;
    entry.state = DownloadState.cancelled;
    _exchange?.cancel(blobId);
    _downloadsChanged();
  }

  Future<void> retryDownload(String blobId) async {
    final entry = _downloads[blobId];
    if (entry == null || entry.state == DownloadState.downloading) return;
    try {
      await download(entry.attachment, holders: entry.holders);
    } on MediaException {
      return;
    }
  }

  void clearFinishedDownloads() {
    _downloads.removeWhere((_, entry) => entry.state != DownloadState.downloading);
    _downloadsChanged();
  }

  static String _newId() => Kdf.randomBytes(16).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  Future<Attachment> upload(PreparedFile file, {bool allowStreaming = true}) async {
    final size = file.length;
    if (allowStreaming && Attachment.shouldStream(file.mime, size)) return _uploadStreamed(file);
    if (size > Attachment.maxSize) throw const MediaException('ERR_FILE_TOO_LARGE');
    final plainBytes = file.bytes.isNotEmpty ? file.bytes : await file.readSegment(0, size);
    final key = Kdf.randomBytes(32);
    final nonce = Kdf.randomBytes(12);
    final sealed = Uint8List.fromList(await Aead.sealWithNonce(SecretKey(key), nonce, plainBytes, aad: _aad));
    final blobId = _newId();
    final digest = kIsWeb || sealed.length < Aead.offloadAt ? sha256.convert(sealed).toString() : await _digestApart(sealed);
    await vault.store(blobId: blobId, plaintext: plainBytes, key: key, nonce: nonce, digest: digest, mime: file.mime);
    final attachment = Attachment(
      blobId: blobId,
      key: base64Encode(key),
      digest: digest,
      name: file.name,
      mime: file.mime,
      size: size,
      kind: file.kind,
      width: file.width,
      height: file.height,
      preview: file.preview,
      durationMs: file.durationMs,
      waveform: file.waveform,
      transcript: file.transcript,
    );
    _remember(blobId, plainBytes);
    return attachment;
  }

  static const uploadBatch = 16;
  static const uploadCores = 4;

  static Future<Uint8List> _sealApart((List<int>, int, int, List<Uint8List>) input) => Isolate.run(() => _sealHashes(input));

  static Future<String> _digestApart(List<int> data) => Isolate.run(() => sha256.convert(data).toString());

  static Future<Uint8List> _sealHashes((List<int>, int, int, List<Uint8List>) input) async {
    final (key, first, segments, plains) = input;
    final hashes = BytesBuilder(copy: false);
    for (final (offset, plain) in plains.indexed) {
      final index = first + offset;
      hashes.add(SegmentedMedia.hash(await SegmentedMedia.seal(key, index, index == segments - 1, plain)));
    }
    return hashes.takeBytes();
  }

  Future<Attachment> _uploadStreamed(PreparedFile file) async {
    final size = file.length;
    if (size > Attachment.maxStreamSize) throw const MediaException('ERR_FILE_TOO_LARGE');
    final key = Kdf.randomBytes(32);
    final blobId = _newId();
    final segments = SegmentedMedia.count(size);
    await vault.beginStream(blobId: blobId, key: key, size: size);
    final hashes = Uint8List(segments * SegmentedMedia.hashLength);
    final pending = <Future<void>>[];
    try {
      for (var first = 0; first < segments; first += uploadBatch) {
        final last = first + uploadBatch > segments ? segments : first + uploadBatch;
        final plains = [
          for (var index = first; index < last; index++) await file.readSegment(index * SegmentedMedia.segmentSize, SegmentedMedia.plainLength(size, index)),
        ];
        final sealing = kIsWeb ? _sealHashes((key, first, segments, plains)) : _sealApart((key, first, segments, plains));
        pending.add(sealing.then((value) => hashes.setAll(first * SegmentedMedia.hashLength, value)));
        await Future.wait([for (var index = first; index < last; index++) vault.putSegment(blobId, index, plains[index - first])]);
        if (pending.length >= uploadCores) await pending.removeAt(0);
      }
      await Future.wait(pending);
    } on Object {
      for (final future in pending) {
        future.ignore();
      }
      rethrow;
    }
    if (!await vault.setManifest(blobId, hashes)) throw const MediaException('ERR_MEDIA_TAMPERED');
    return Attachment(
      blobId: blobId,
      key: base64Encode(key),
      digest: SegmentedMedia.digestOf(hashes),
      name: file.name,
      mime: file.mime,
      size: size,
      kind: file.kind,
      width: file.width,
      height: file.height,
      preview: file.preview,
      durationMs: file.durationMs,
      streamed: true,
    );
  }

  Future<void> saveToFile(Attachment attachment, String destinationPath, {Iterable<String> holders = const []}) async {
    if (attachment.streamed) {
      await fetchAll(attachment, holders);
    } else {
      await download(attachment, holders: holders);
    }
    final ok = await vault.assembleToFile(attachment.blobId, destinationPath);
    if (!ok) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
  }

  final Map<String, Future<Uint8List>> _manifests = {};
  final Map<String, Future<bool>> _segmentFetches = {};

  Future<Uint8List> _manifest(Attachment attachment, Iterable<String> holders) {
    final running = _manifests[attachment.blobId];
    if (running != null) return running;
    final future = _loadManifest(attachment, holders);
    _manifests[attachment.blobId] = future;
    return future.whenComplete(() => _manifests.remove(attachment.blobId));
  }

  Future<Uint8List> _loadManifest(Attachment attachment, Iterable<String> holders) async {
    if (!attachment.streamed) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    await vault.beginStream(blobId: attachment.blobId, key: base64Decode(attachment.key), size: attachment.size, digest: attachment.digest);
    final stored = await vault.manifest(attachment.blobId);
    if (stored != null) return stored;
    final exchange = _exchange;
    if (exchange == null) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    final fetched = await exchange.fetchManifest(attachment.blobId, holders, SegmentedMedia.count(attachment.size));
    if (fetched == null) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    if (SegmentedMedia.digestOf(fetched) != attachment.digest || !await vault.setManifest(attachment.blobId, fetched)) {
      throw const MediaException('ERR_MEDIA_TAMPERED');
    }
    return fetched;
  }

  Future<void> ensureSegments(Attachment attachment, Iterable<String> holders, int from, int to) async {
    final manifest = await _manifest(attachment, holders);
    final total = SegmentedMedia.count(attachment.size);
    final last = to > total ? total : to;
    final state = await vault.streamState(attachment.blobId);
    if (state == null) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    final waits = <Future<bool>>[];
    var batch = <int>[];
    void flush() {
      if (batch.isEmpty) return;
      final indexes = batch;
      batch = [];
      final completer = Completer<bool>();
      for (final index in indexes) {
        _segmentFetches['${attachment.blobId}|$index'] = completer.future;
      }
      waits.add(completer.future);
      completer.complete(_fetchSegments(attachment, holders, manifest, indexes.first, indexes.length));
    }

    for (var index = from < 0 ? 0 : from; index < last; index++) {
      final pending = _segmentFetches['${attachment.blobId}|$index'];
      if (state.has(index) || pending != null) {
        flush();
        if (pending != null) waits.add(pending);
        continue;
      }
      batch.add(index);
      if (batch.length == BlobExchange.maxSegmentsPerRequest) flush();
    }
    flush();
    final results = await Future.wait(waits);
    if (results.contains(false)) {
      final entry = _downloads[attachment.blobId];
      if (entry?.state == DownloadState.cancelled) throw const MediaException('ERR_MEDIA_CANCELLED');
      throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    }
  }

  Future<bool> _fetchSegments(Attachment attachment, Iterable<String> holders, Uint8List manifest, int from, int count) async {
    try {
      final exchange = _exchange;
      if (exchange == null) return false;
      final bytes = await exchange.fetchSegments(attachment.blobId, holders, attachment.size, from, count);
      if (bytes == null) return false;
      final key = base64Decode(attachment.key);
      final total = SegmentedMedia.count(attachment.size);
      var offset = 0;
      for (var index = from; index < from + count; index++) {
        final length = SegmentedMedia.sealedLength(attachment.size, index);
        final sealed = Uint8List.sublistView(bytes, offset, offset + length);
        offset += length;
        if (!SegmentedMedia.matches(manifest, index, sealed)) return false;
        final plain = await SegmentedMedia.open(key, index, index == total - 1, sealed);
        if (plain == null) return false;
        await vault.putSegment(attachment.blobId, index, plain);
      }
      final entry = _downloads[attachment.blobId];
      final state = await vault.streamState(attachment.blobId);
      if (entry != null && entry.state == DownloadState.downloading && state != null) {
        entry.received = (state.available * SegmentedMedia.segmentSize).clamp(0, attachment.size);
        _downloadsChanged();
      }
      if (state != null && state.complete && _arrived.add(attachment.blobId)) onArrived?.call(attachment);
      return true;
    } on Exception {
      return false;
    } finally {
      for (var index = from; index < from + count; index++) {
        unawaited(_segmentFetches.remove('${attachment.blobId}|$index'));
      }
    }
  }

  Future<StreamState?> streamState(Attachment attachment) => vault.streamState(attachment.blobId);

  StreamedMedia stream(Attachment attachment, Iterable<String> holders) {
    _exchange?.resume(attachment.blobId);
    return StreamedMedia._(this, attachment, holders.toList());
  }

  final Map<String, Future<void>> _fetches = {};

  Future<void> fetchAll(Attachment attachment, Iterable<String> holders) => _fetches[attachment.blobId] ??=
      () async {
        if (await vault.contains(attachment.blobId)) return;
        final entry = _track(attachment, holders);
        await _fetchStreamed(attachment, holders, entry);
        entry
          ..state = DownloadState.done
          ..received = attachment.size;
        _downloadsChanged();
      }().whenComplete(() {
        _fetches.remove(attachment.blobId);
      });

  Future<Uint8List> _loadStreamed(Attachment attachment, Iterable<String> holders) async {
    if (attachment.size > Attachment.maxInMemory) throw const MediaException('ERR_FILE_TOO_LARGE');
    await fetchAll(attachment, holders);
    final plain = await vault.plaintext(attachment.blobId);
    if (plain == null || plain.length != attachment.size) throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    _remember(attachment.blobId, plain);
    return plain;
  }

  Future<void> _fetchStreamed(Attachment attachment, Iterable<String> holders, DownloadEntry entry) async {
    _exchange?.resume(attachment.blobId);
    final total = SegmentedMedia.count(attachment.size);
    final window = (await _exchange?.profile())?.window ?? BlobExchange.maxSegmentsPerRequest * 2;
    Future<void>? ahead;
    try {
      for (var from = 0; from < total; from += window) {
        if (entry.state == DownloadState.cancelled) throw const MediaException('ERR_MEDIA_CANCELLED');
        final current = ahead ?? ensureSegments(attachment, holders, from, from + window);
        ahead = from + window < total ? ensureSegments(attachment, holders, from + window, from + window * 2) : null;
        await current;
      }
    } on MediaException catch (error) {
      ahead?.ignore();
      if (entry.state == DownloadState.cancelled) throw const MediaException('ERR_MEDIA_CANCELLED');
      entry
        ..state = DownloadState.failed
        ..error = error.code;
      _downloadsChanged();
      rethrow;
    }
  }

  Future<void> release(Attachment attachment) async {
    forget(attachment);
    await vault.delete(attachment.blobId);
    await legacy?.delete(attachment.blobId);
  }

  Future<bool> isPermanent(Attachment attachment) => vault.isPermanent(attachment.blobId);

  Future<bool> setPermanent(Attachment attachment, bool permanent, {Iterable<String> holders = const []}) async {
    if (permanent && !await vault.contains(attachment.blobId)) await download(attachment, holders: holders);
    return vault.setPermanent(attachment.blobId, permanent);
  }

  void clearMemory() {
    _cache.clear();
    _cached = 0;
  }

  void forget(Attachment attachment) {
    _cached -= _cache.remove(attachment.blobId)?.length ?? 0;
  }

  Uint8List? cached(Attachment attachment) {
    final bytes = _cache.remove(attachment.blobId);
    if (bytes != null) _cache[attachment.blobId] = bytes;
    return bytes;
  }

  Future<Uint8List?> local(Attachment attachment) async {
    final hit = cached(attachment);
    if (hit != null) return hit;
    final stored = await vault.plaintext(attachment.blobId);
    if (stored != null && stored.length == attachment.size) {
      _remember(attachment.blobId, stored);
      return stored;
    }
    final old = attachment.streamed ? null : await legacy?.get(attachment.blobId);
    return old != null && _matches(attachment, old) ? download(attachment) : null;
  }

  Future<Uint8List> download(Attachment attachment, {Iterable<String> holders = const [], bool persist = true}) {
    final hit = cached(attachment);
    if (hit != null) return Future.value(hit);
    return _inFlight[attachment.blobId] ??= _load(attachment, holders, persist).whenComplete(() {
      _inFlight.remove(attachment.blobId);
    });
  }

  Future<void> autoDownload(Attachment attachment, {Iterable<String> holders = const []}) async {
    if (cached(attachment) != null) return;
    final category = switch (attachment.kind) {
      AttachmentKind.image => 'photo',
      AttachmentKind.audio => 'audio',
      AttachmentKind.file => attachment.mime.startsWith('video/') ? 'video' : 'file',
    };
    final profile = await _exchange?.profile();
    if (profile != null && profile.prefetches(category, attachment.size)) {
      await (attachment.streamed ? fetchAll(attachment, holders) : download(attachment, holders: holders)).then<void>((_) {}, onError: (Object _) {});
      return;
    }
    if (!shouldAutoDownload(
      mode: DownloadMode.fromString(_autoDownloadMode),
      categories: _autoDownloadCategories,
      limitMb: _autoDownloadLimitMb,
      mediaType: category,
      sizeBytes: attachment.size,
    )) {
      return;
    }
    if (!_autoDownloadOnMobileData && await NetworkCost.metered()) return;
    await (attachment.streamed ? fetchAll(attachment, holders) : download(attachment, holders: holders)).then<void>((_) {}, onError: (Object _) {});
  }

  String _autoDownloadMode = 'never';
  List<String> _autoDownloadCategories = const [];
  int _autoDownloadLimitMb = 25;

  bool _autoDownloadOnMobileData = false;

  TransferLevel _transferLevel = TransferLevel.max;

  TransferLevel get transferLevel => _transferLevel;

  set transferLevel(TransferLevel level) {
    _transferLevel = level;
    _exchange?.level = level;
  }

  void setAutoDownloadPolicy({required String mode, required List<String> categories, required int limitMb, bool onMobileData = false}) {
    _autoDownloadMode = mode;
    _autoDownloadOnMobileData = onMobileData;
    _autoDownloadCategories = categories;
    _autoDownloadLimitMb = limitMb;
  }

  bool _matches(Attachment attachment, Uint8List sealed) => sha256.convert(sealed).toString() == attachment.digest;

  Future<Uint8List> _open(Attachment attachment, Uint8List sealed) async {
    final List<int> plain;
    try {
      plain = await Aead.open(SecretKey(base64Decode(attachment.key)), sealed, aad: _aad);
    } on SecretBoxAuthenticationError {
      throw const MediaException('ERR_MEDIA_TAMPERED');
    }
    if (plain.length != attachment.size) throw const MediaException('ERR_MEDIA_TAMPERED');
    return Uint8List.fromList(plain);
  }

  Future<void> _keep(Attachment attachment, Uint8List sealed, Uint8List plain) => vault.store(
    blobId: attachment.blobId,
    plaintext: plain,
    key: base64Decode(attachment.key),
    nonce: Aead.nonceOf(sealed),
    digest: attachment.digest,
    mime: attachment.mime,
  );

  Future<Uint8List> _load(Attachment attachment, Iterable<String> holders, bool persist) async {
    final stored = await vault.plaintext(attachment.blobId);
    if (stored != null && stored.length == attachment.size) {
      _remember(attachment.blobId, stored);
      return stored;
    }
    if (attachment.streamed) return _loadStreamed(attachment, holders);
    final old = await legacy?.get(attachment.blobId);
    if (old != null && _matches(attachment, old)) {
      final plain = await _open(attachment, old);
      await _keep(attachment, old, plain);
      await legacy?.delete(attachment.blobId);
      _remember(attachment.blobId, plain);
      return plain;
    }
    final entry = _track(attachment, holders);
    void fail(String code) {
      if (entry.state == DownloadState.downloading) {
        entry
          ..state = DownloadState.failed
          ..error = code;
      }
      _downloadsChanged();
    }

    final sealed = await _exchange?.fetch(attachment.blobId, holders);
    if (entry.state == DownloadState.cancelled) throw const MediaException('ERR_MEDIA_CANCELLED');
    if (sealed == null) {
      fail('ERR_MEDIA_UNAVAILABLE');
      throw const MediaException('ERR_MEDIA_UNAVAILABLE');
    }
    if (!_matches(attachment, sealed)) {
      fail('ERR_MEDIA_TAMPERED');
      throw const MediaException('ERR_MEDIA_TAMPERED');
    }
    final Uint8List plain;
    try {
      plain = await _open(attachment, sealed);
    } on MediaException catch (error) {
      fail(error.code);
      rethrow;
    }
    entry
      ..state = DownloadState.done
      ..received = attachment.size;
    _downloadsChanged();
    if (persist) {
      await _keep(attachment, sealed, plain);
      onArrived?.call(attachment);
    }
    _remember(attachment.blobId, plain);
    return plain;
  }

  DownloadEntry _track(Attachment attachment, Iterable<String> holders) {
    final entry = DownloadEntry(attachment: attachment, holders: holders.toList(), startedAt: DateTime.now());
    _downloads
      ..remove(attachment.blobId)
      ..[attachment.blobId] = entry;
    while (_downloads.length > maxDownloadEntries) {
      final oldest = _downloads.entries.where((item) => item.value.state != DownloadState.downloading).firstOrNull;
      if (oldest == null) break;
      _downloads.remove(oldest.key);
    }
    _downloadsChanged();
    return entry;
  }

  void _remember(String blobId, Uint8List bytes) {
    if (bytes.length > cacheLimit ~/ 4) return;
    _cached -= _cache.remove(blobId)?.length ?? 0;
    _cache[blobId] = bytes;
    _cached += bytes.length;
    while (_cached > cacheLimit && _cache.isNotEmpty) {
      final oldest = _cache.keys.first;
      _cached -= _cache.remove(oldest)!.length;
    }
  }
}

class StreamedMedia {
  StreamedMedia._(this._service, this.attachment, this._holders);

  final MediaService _service;
  final Attachment attachment;
  final List<String> _holders;
  final LinkedHashMap<int, Uint8List> _plain = LinkedHashMap();

  static const _readAhead = 16;
  static const _keptSegments = 6;

  int get size => attachment.size;

  Future<void> ensure(int start, int end) async {
    if (end <= start) return;
    final first = start ~/ SegmentedMedia.segmentSize;
    final last = (end - 1) ~/ SegmentedMedia.segmentSize + 1;
    await _service.ensureSegments(attachment, _holders, first, last);
    unawaited(_service.ensureSegments(attachment, _holders, last, last + _readAhead).then((_) {}, onError: (Object _) {}));
  }

  Future<Uint8List?> read(int start, int end) async {
    if (start < 0 || end > size || end <= start) return null;
    final output = BytesBuilder(copy: false);
    var offset = start;
    while (offset < end) {
      final index = offset ~/ SegmentedMedia.segmentSize;
      final segment = await _segment(index);
      if (segment == null) return null;
      final base = index * SegmentedMedia.segmentSize;
      final until = end < base + segment.length ? end : base + segment.length;
      output.add(Uint8List.sublistView(segment, offset - base, until - base));
      offset = until;
    }
    return output.takeBytes();
  }

  Future<Uint8List?> _segment(int index) async {
    final kept = _plain.remove(index);
    if (kept != null) return _plain[index] = kept;
    var plain = await _service.vault.segment(attachment.blobId, index);
    if (plain == null) {
      try {
        await _service.ensureSegments(attachment, _holders, index, index + 1);
      } on MediaException {
        return null;
      }
      plain = await _service.vault.segment(attachment.blobId, index);
      if (plain == null) return null;
    }
    _plain[index] = plain;
    while (_plain.length > _keptSegments) {
      _plain.remove(_plain.keys.first);
    }
    return plain;
  }
}
