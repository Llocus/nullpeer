import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import '../providers/appearance_provider.dart';

typedef ThemeSend = Future<bool> Function(String type, Map<String, dynamic> body);

class ThemePhotos {
  ThemePhotos(this.folder);

  final Future<Directory?> Function() folder;
  final _paths = <String, String>{};

  static final _hashPattern = RegExp(r'^[0-9a-f]{64}$');
  static const maxBytes = 12 << 20;

  static ThemePhotos device() => ThemePhotos(() async {
    if (kIsWeb) return null;
    return Directory('${(await getApplicationSupportDirectory()).path}/backgrounds');
  });

  static bool validHash(String hash) => _hashPattern.hasMatch(hash);

  Future<String?> hashOf(String path) async {
    if (kIsWeb) return null;
    final name = path.split(Platform.pathSeparator).last;
    final stem = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
    if (validHash(stem)) {
      _paths[stem] = path;
      return stem;
    }
    final file = File(path);
    if (!await file.exists()) return null;
    final hash = sha256.convert(await file.readAsBytes()).toString();
    _paths[hash] = path;
    return hash;
  }

  Future<String?> pathFor(String hash) async {
    if (kIsWeb) return null;
    final known = _paths[hash];
    if (known != null && await File(known).exists()) return known;
    final dir = await folder();
    if (dir == null || !await dir.exists()) return null;
    await for (final entry in dir.list()) {
      final name = entry.path.split(Platform.pathSeparator).last;
      if (entry is File && name.startsWith('$hash.')) return _paths[hash] = entry.path;
    }
    return null;
  }

  Future<String?> targetFor(String hash) async {
    final dir = await folder();
    return dir == null ? null : '${dir.path}/$hash.jpg';
  }

  Future<Uint8List?> read(String hash) async {
    final path = await pathFor(hash);
    if (path == null) return null;
    final bytes = await File(path).readAsBytes();
    return bytes.length > maxBytes ? null : bytes;
  }

  Future<String?> write(String hash, Uint8List bytes) async {
    if (sha256.convert(bytes).toString() != hash) return null;
    final dir = await folder();
    if (dir == null) return null;
    await dir.create(recursive: true);
    final path = '${dir.path}/$hash.jpg';
    await File(path).writeAsBytes(bytes, flush: true);
    return _paths[hash] = path;
  }
}

class ThemeSync {
  ThemeSync({required this.userId, required this.notifier, required this.send, required this.photos}) {
    _changes = notifier.localChanges.listen((_) => unawaited(announce()));
  }

  final String userId;
  final AppearanceNotifier notifier;
  final ThemeSend send;
  final ThemePhotos photos;
  late final StreamSubscription<void> _changes;
  final _incoming = <String, List<String?>>{};

  static const stateFrame = 'theme_state';
  static const photoWantFrame = 'theme_photo_want';
  static const photoPartFrame = 'theme_photo_part';
  static const frames = [stateFrame, photoWantFrame, photoPartFrame];
  static const partBytes = 96 << 10;
  static const maxParts = ThemePhotos.maxBytes ~/ partBytes + 1;
  static const maxFriends = 2000;

  Future<String> _outgoing(String background) async {
    if (!background.startsWith('file:')) return background;
    final hash = await photos.hashOf(background.substring(5));
    return hash == null ? 'none' : 'photo:$hash';
  }

  Future<Map<String, Object?>> _portable() async {
    final snapshot = notifier.snapshot();
    final theme = Map<String, Object?>.from(snapshot['theme']! as Map);
    theme['background'] = await _outgoing(theme['background'] as String? ?? 'none');
    final friends = Map<String, Object?>.from(theme['friends'] as Map? ?? const {});
    for (final entry in friends.entries.toList()) {
      final style = Map<String, Object?>.from(entry.value! as Map);
      final background = style['background'];
      if (background is String) style['background'] = await _outgoing(background);
      friends[entry.key] = style;
    }
    theme['friends'] = friends;
    return {...snapshot, 'theme': theme};
  }

  Future<void> announce({bool reply = false}) async {
    await send(stateFrame, {...await _portable(), if (reply) 'r': true});
  }

  void peerReady(String user) {
    if (user == userId) unawaited(announce());
  }

  Future<void> onFrame(String sender, String type, Map<String, dynamic> body) async {
    if (sender != userId) return;
    switch (type) {
      case stateFrame:
        await _onState(body);
      case photoWantFrame:
        await _onPhotoWant(body);
      case photoPartFrame:
        await _onPhotoPart(body);
    }
  }

  Future<String> _local(String background, Set<String> missing) async {
    if (!background.startsWith('photo:')) return background;
    final hash = background.substring(6);
    if (!ThemePhotos.validHash(hash)) return 'none';
    final path = await photos.pathFor(hash);
    if (path != null) return 'file:$path';
    missing.add(hash);
    final target = await photos.targetFor(hash);
    return target == null ? 'none' : 'file:$target';
  }

  Future<void> _onState(Map<String, dynamic> body) async {
    final at = body['at'];
    final theme = body['theme'];
    if (at is! int || theme is! Map) return;
    if (at < notifier.updatedAt) {
      if (body['r'] != true) await announce(reply: true);
      return;
    }
    if (at == notifier.updatedAt) return;
    final missing = <String>{};
    final local = Map<String, Object?>.from(theme);
    final background = local['background'];
    local['background'] = background is String ? await _local(background, missing) : 'none';
    final friends = local['friends'];
    if (friends is Map && friends.length <= maxFriends) {
      final mapped = <String, Object?>{};
      for (final entry in friends.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final style = Map<String, Object?>.from(entry.value as Map);
        final friendBackground = style['background'];
        if (friendBackground is String) style['background'] = await _local(friendBackground, missing);
        mapped[entry.key as String] = style;
      }
      local['friends'] = mapped;
    } else {
      local.remove('friends');
    }
    final applied = await notifier.applySnapshot({...body, 'theme': local});
    if (applied && missing.isNotEmpty) await send(photoWantFrame, {'hashes': missing.toList()});
  }

  Future<void> _onPhotoWant(Map<String, dynamic> body) async {
    final hashes = body['hashes'];
    if (hashes is! List || hashes.length > 64) return;
    for (final hash in hashes.whereType<String>().where(ThemePhotos.validHash)) {
      final bytes = await photos.read(hash);
      if (bytes == null) continue;
      final total = (bytes.length / partBytes).ceil();
      for (var index = 0; index < total; index++) {
        final end = ((index + 1) * partBytes).clamp(0, bytes.length);
        await send(photoPartFrame, {'hash': hash, 'index': index, 'total': total, 'data': base64Encode(bytes.sublist(index * partBytes, end))});
      }
    }
  }

  Future<void> _onPhotoPart(Map<String, dynamic> body) async {
    final hash = body['hash'];
    final index = body['index'];
    final total = body['total'];
    final data = body['data'];
    if (hash is! String || !ThemePhotos.validHash(hash) || index is! int || total is! int || data is! String) return;
    if (total < 1 || total > maxParts || index < 0 || index >= total) return;
    final parts = _incoming.putIfAbsent(hash, () => List<String?>.filled(total, null));
    if (parts.length != total) return;
    parts[index] = data;
    if (parts.any((part) => part == null)) return;
    _incoming.remove(hash);
    final bytes = BytesBuilder(copy: false);
    try {
      for (final part in parts) {
        bytes.add(base64Decode(part!));
      }
    } on FormatException {
      return;
    }
    final path = await photos.write(hash, bytes.takeBytes());
    if (path == null) return;
    await FileImage(File(path)).evict();
    notifier.refresh();
  }

  Future<void> dispose() => _changes.cancel();
}
