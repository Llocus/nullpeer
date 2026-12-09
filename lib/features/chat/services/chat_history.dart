import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/crypto/aead.dart';
import '../../../core/crypto/kdf.dart';
import '../../profile/profile.dart';
import '../../calls/models/call.dart';
import '../../groups/models/group_state.dart';
import '../models/chat_message.dart';
import '../models/contact_settings.dart';
import '../../../core/storage/device_secret_storage.dart';

class PendingOperation {
  const PendingOperation({required this.id, required this.peerId, required this.type, required this.body});

  final String id;
  final String peerId;
  final String type;
  final Map<String, dynamic> body;

  Map<String, dynamic> toJson() => {'id': id, 'peer': peerId, 'type': type, 'body': body};

  static PendingOperation? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final peer = json['peer'];
    final type = json['type'];
    final body = json['body'];
    if (id is! String || peer is! String || type is! String || body is! Map) return null;
    return PendingOperation(id: id, peerId: peer, type: type, body: body.cast<String, dynamic>());
  }
}

class ChatSnapshot {
  const ChatSnapshot({
    this.conversations = const {},
    this.pinned = const [],
    this.archived = const {},
    this.profiles = const {},
    this.unread = const {},
    this.operations = const [],
    this.awaiting = const {},
    this.nicknames = const {},
    this.mutes = const {},
    this.calls = const [],
    this.groups = const [],
    this.leftGroups = const {},
    this.groupSince = const {},
    this.ephemeral = const {},
  });

  final Map<String, List<ChatMessage>> conversations;
  final List<String> pinned;
  final Set<String> archived;
  final Map<String, Profile> profiles;
  final Map<String, int> unread;
  final List<PendingOperation> operations;
  final Map<String, Set<String>> awaiting;
  final Map<String, String> nicknames;
  final Map<String, Mute> mutes;
  final List<CallRecord> calls;
  final List<GroupState> groups;
  final Set<String> leftGroups;
  final Map<String, int> groupSince;
  final Map<String, int> ephemeral;

  Map<String, dynamic> toJson({int limit = 500}) {
    final kept = {for (final entry in conversations.entries) entry.key: entry.value.skip(entry.value.length > limit ? entry.value.length - limit : 0).toList()};
    final tracked = {
      for (final messages in kept.values)
        for (final message in messages) message.id,
      for (final operation in operations) operation.id,
    };
    return {
      'conversations': {
        for (final entry in kept.entries) entry.key: [for (final message in entry.value) message.toJson()],
      },
      'pinned': pinned,
      'archived': archived.toList(),
      'profiles': {for (final entry in profiles.entries) entry.key: entry.value.toJson()},
      'unread': unread,
      'operations': [for (final operation in operations) operation.toJson()],
      'awaiting': {
        for (final entry in awaiting.entries)
          if (tracked.contains(entry.key)) entry.key: entry.value.toList(),
      },
      'nicknames': nicknames,
      'mutes': {for (final entry in mutes.entries) entry.key: entry.value.toJson()},
      'calls': [for (final call in calls.take(CallRecord.maxRecords)) call.toJson()],
      'groups': [for (final group in groups) group.toJson()],
      'left_groups': leftGroups.toList(),
      'group_since': groupSince,
      'ephemeral': ephemeral,
    };
  }

  factory ChatSnapshot.fromJson(Map<String, dynamic> json) {
    final conversations = json['conversations'];
    final profiles = json['profiles'];
    final unread = json['unread'];
    final awaiting = json['awaiting'];
    final nicknames = json['nicknames'];
    final mutes = json['mutes'];
    final calls = json['calls'];
    final groups = json['groups'];
    final groupSince = json['group_since'];
    return ChatSnapshot(
      conversations: {
        if (conversations is Map)
          for (final entry in conversations.entries)
            if (entry.value is List)
              entry.key as String: [for (final item in (entry.value as List).whereType<Map<String, dynamic>>()) ?ChatMessage.fromJson(item)],
      },
      pinned: (json['pinned'] as List? ?? const []).whereType<String>().toList(),
      archived: (json['archived'] as List? ?? const []).whereType<String>().toSet(),
      profiles: {
        if (profiles is Map)
          for (final entry in profiles.entries) entry.key as String: ?Profile.fromJson(entry.value),
      },
      operations: [for (final item in json['operations'] as List? ?? const []) ?PendingOperation.fromJson(item)],
      nicknames: {
        if (nicknames is Map)
          for (final entry in nicknames.entries)
            if (entry.key is String && entry.value is String && Nickname.clean(entry.value as String).isNotEmpty)
              entry.key as String: Nickname.clean(entry.value as String),
      },
      groups: [
        if (groups is List)
          for (final item in groups) ?GroupState.fromJson(item),
      ],
      leftGroups: (json['left_groups'] as List? ?? const []).whereType<String>().where(GroupState.isGroupId).toSet(),
      groupSince: {
        if (groupSince is Map)
          for (final entry in groupSince.entries)
            if (entry.key is String && GroupState.isGroupId(entry.key as String) && entry.value is int) entry.key as String: entry.value as int,
      },
      calls: [
        if (calls is List)
          for (final item in calls.take(CallRecord.maxRecords)) ?CallRecord.fromJson(item),
      ],
      ephemeral: {
        if (json['ephemeral'] is Map)
          for (final entry in (json['ephemeral'] as Map).entries)
            if (entry.key is String && entry.value is int) entry.key as String: entry.value as int,
      },
      mutes: {
        if (mutes is Map)
          for (final entry in mutes.entries)
            if (entry.key is String) entry.key as String: ?Mute.fromJson(entry.value),
      },
      awaiting: {
        if (awaiting is Map)
          for (final entry in awaiting.entries)
            if (entry.key is String && entry.value is List) entry.key as String: (entry.value as List).whereType<String>().toSet(),
      },
      unread: {
        if (unread is Map)
          for (final entry in unread.entries)
            if (entry.value case final int count when count > 0) entry.key as String: count,
      },
    );
  }
}

abstract interface class ChatHistory {
  Future<ChatSnapshot> load();
  Future<void> save(ChatSnapshot snapshot);
}

class MemoryChatHistory implements ChatHistory {
  ChatSnapshot stored = const ChatSnapshot();

  @override
  Future<ChatSnapshot> load() async => ChatSnapshot.fromJson(jsonDecode(jsonEncode(stored.toJson())) as Map<String, dynamic>);

  @override
  Future<void> save(ChatSnapshot snapshot) async => stored = snapshot;
}

class EncryptedChatHistory implements ChatHistory {
  EncryptedChatHistory(this.userId, {FlutterSecureStorage? secure, Future<Directory?> Function()? folder})
    : _secure = secure ?? const DeviceSecretStorage(),
      _folder = folder ?? _defaultFolder;

  final String userId;
  final FlutterSecureStorage _secure;
  final Future<Directory?> Function() _folder;
  Future<void> _writing = Future.value();

  String get _dataKey => 'nullpeer.history.$userId';
  String get _secretKey => 'nullpeer.history_key.$userId';

  static Future<Directory?> _defaultFolder() async => kIsWeb ? null : Directory(p.join((await getApplicationSupportDirectory()).path, 'history'));

  Future<List<int>> _key() async {
    var encoded = await _secure.read(key: _secretKey);
    if (encoded == null) {
      encoded = base64Encode(Kdf.randomBytes(32));
      await _secure.write(key: _secretKey, value: encoded);
    }
    return base64Decode(encoded);
  }

  Future<File?> _file() async {
    final folder = await _folder();
    return folder == null ? null : File(p.join(folder.path, '$userId.bin'));
  }

  @override
  Future<ChatSnapshot> load() async {
    final file = await _file();
    final preferences = await SharedPreferences.getInstance();
    final stored = file != null && file.existsSync() ? await file.readAsString() : preferences.getString(_dataKey);
    if (stored == null) return const ChatSnapshot();
    try {
      final decoded = jsonDecode(await Aead.openText(SecretKey(await _key()), stored));
      if (decoded is! Map<String, dynamic>) return const ChatSnapshot();
      if (file != null && preferences.containsKey(_dataKey)) {
        await _write(file, stored);
        await preferences.remove(_dataKey);
      }
      return ChatSnapshot.fromJson(decoded);
    } on SecretBoxAuthenticationError {
      return const ChatSnapshot();
    } on FormatException {
      return const ChatSnapshot();
    }
  }

  @override
  Future<void> save(ChatSnapshot snapshot) {
    final plain = jsonEncode(snapshot.toJson());
    return _writing = _writing.then((_) async {
      final sealed = await Aead.sealText(SecretKey(await _key()), plain);
      final file = await _file();
      if (file == null) {
        await (await SharedPreferences.getInstance()).setString(_dataKey, sealed);
      } else {
        await _write(file, sealed);
      }
    });
  }

  static Future<void> _write(File file, String contents) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(file.path);
  }
}
