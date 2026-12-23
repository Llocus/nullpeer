import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

enum AttachmentKind { image, file, audio }

class Attachment {
  const Attachment({
    required this.blobId,
    required this.key,
    required this.digest,
    required this.name,
    required this.mime,
    required this.size,
    required this.kind,
    this.width = 0,
    this.height = 0,
    this.preview = '',
    this.durationMs = 0,
    this.waveform = '',
    this.transcript = '',
    this.streamed = false,
  });

  final String blobId;
  final String key;
  final String digest;
  final String name;
  final String mime;
  final int size;
  final AttachmentKind kind;
  final int width;
  final int height;
  final String preview;
  final int durationMs;
  final String waveform;
  final String transcript;
  final bool streamed;

  static const maxTranscriptLength = 6000;

  static const maxSize = 64 << 20;
  static const maxStreamSize = 512 * 1024 * 1024 * 1024;
  static const maxInMemory = 512 << 20;
  static const streamThreshold = 8 << 20;

  static bool streamable(String mime) => mime.startsWith('video/') || mime.startsWith('audio/');

  static bool shouldStream(String mime, int size) => size > (streamable(mime) ? streamThreshold : maxSize);

  static const int limit = kIsWeb ? maxInMemory : maxStreamSize;
  static const maxPreviewLength = 32 << 10;
  static final _blobPattern = RegExp(r'^[0-9a-f]{32}$');
  static final _digestPattern = RegExp(r'^[0-9a-f]{64}$');

  bool get isImage => kind == AttachmentKind.image;

  bool get isAudio => kind == AttachmentKind.audio;

  bool get isFileKind => kind == AttachmentKind.file;

  static const maxWaveformLength = 128;

  List<int> get levels {
    if (waveform.isEmpty) return const [];
    try {
      return base64Decode(waveform);
    } on FormatException {
      return const [];
    }
  }

  @override
  bool operator ==(Object other) => other is Attachment && other.blobId == blobId && other.digest == digest && other.key == key;

  @override
  int get hashCode => Object.hash(blobId, digest);

  Uint8List? get previewBytes {
    if (preview.isEmpty) return null;
    try {
      return base64Decode(preview);
    } on FormatException {
      return null;
    }
  }

  static String safeName(String name) {
    final base = name.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_').trim();
    final trimmed = base.length > 120 ? base.substring(base.length - 120) : base;
    return trimmed.isEmpty || trimmed == '.' || trimmed == '..' ? 'file' : trimmed;
  }

  Map<String, dynamic> toJson() => {
    'blob': blobId,
    'key': key,
    'digest': digest,
    'name': name,
    'mime': mime,
    'size': size,
    'kind': kind.name,
    if (width > 0) 'width': width,
    if (height > 0) 'height': height,
    if (preview.isNotEmpty) 'preview': preview,
    if (durationMs > 0) 'duration_ms': durationMs,
    if (waveform.isNotEmpty) 'waveform': waveform,
    if (transcript.isNotEmpty) 'transcript': transcript,
    if (streamed) 'streamed': true,
  };

  static Attachment? fromJson(Object? json) {
    if (json is! Map) return null;
    final blob = json['blob'];
    final key = json['key'];
    final digest = json['digest'];
    final name = json['name'];
    final mime = json['mime'];
    final size = json['size'];
    final kind = AttachmentKind.values.asNameMap()[json['kind']];
    final width = json['width'] ?? 0;
    final height = json['height'] ?? 0;
    final preview = json['preview'] ?? '';
    final durationMs = json['duration_ms'] ?? 0;
    final waveform = json['waveform'] ?? '';
    final transcript = json['transcript'] ?? '';
    if (transcript is! String || transcript.length > maxTranscriptLength) return null;
    if (blob is! String || !_blobPattern.hasMatch(blob)) return null;
    if (digest is! String || !_digestPattern.hasMatch(digest)) return null;
    if (key is! String || name is! String || mime is! String || size is! int || kind == null) return null;
    if (width is! int || height is! int || preview is! String || preview.length > maxPreviewLength) return null;
    final streamed = json['streamed'] == true;
    if (size < 0 || mime.length > 100) return null;
    if (streamed ? size > maxStreamSize || size <= 0 : size > maxSize) return null;
    if (durationMs is! int || durationMs < 0 || waveform is! String || waveform.length > maxWaveformLength) return null;
    try {
      if (base64Decode(key).length != 32) return null;
    } on FormatException {
      return null;
    }
    return Attachment(
      blobId: blob,
      key: key,
      digest: digest,
      name: safeName(name),
      mime: mime,
      size: size,
      kind: kind,
      width: width,
      height: height,
      preview: preview,
      durationMs: durationMs,
      waveform: waveform,
      transcript: transcript.trim(),
      streamed: streamed,
    );
  }
}
