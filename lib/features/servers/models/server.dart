import 'dart:convert';
import 'dart:typed_data';

import '../../chat/models/attachment.dart';
import '../../chat/models/message_content.dart';
import '../../library/models/library_item.dart';
import '../protocol/member_proof.dart';

final _photos = <String, Uint8List>{};

Uint8List? photoFrom(String encoded) {
  if (encoded.isEmpty) return null;
  final cached = _photos.remove(encoded);
  if (cached != null) return _photos[encoded] = cached;
  final Uint8List bytes;
  try {
    bytes = base64Decode(encoded);
  } on FormatException {
    return null;
  }
  if (_photos.length >= 128) _photos.remove(_photos.keys.first);
  return _photos[encoded] = bytes;
}

class Server {
  const Server({
    required this.id,
    required this.name,
    required this.description,
    required this.owner,
    required this.public,
    this.ownerPublicKey = '',
    this.icon = '',
    this.banner = '',
  });

  final String id;
  final String name;
  final String description;
  final bool owner;
  final bool public;
  final String ownerPublicKey;
  final String icon;
  final String banner;

  factory Server.fromJson(Map<String, dynamic> json) => Server(
    id: json['server_id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    description: json['description'] as String? ?? '',
    owner: json['owner'] == true,
    public: json['public'] == true,
    ownerPublicKey: json['owner_public_key'] as String? ?? '',
    icon: json['icon'] as String? ?? '',
    banner: json['banner'] as String? ?? '',
  );

  Server copyWith({String? id, String? name, String? description, bool? owner, bool? public, String? ownerPublicKey, String? icon, String? banner}) => Server(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    owner: owner ?? this.owner,
    public: public ?? this.public,
    ownerPublicKey: ownerPublicKey ?? this.ownerPublicKey,
    icon: icon ?? this.icon,
    banner: banner ?? this.banner,
  );
}

class ServerPreview {
  const ServerPreview({required this.id, required this.name, required this.description});

  final String id;
  final String name;
  final String description;

  factory ServerPreview.fromJson(Map<String, dynamic> json) =>
      ServerPreview(id: json['server_id'] as String? ?? '', name: json['name'] as String? ?? '', description: json['description'] as String? ?? '');
}

class ServerConfig {
  const ServerConfig({required this.serverId, required this.key, required this.ownerKey, required this.public, required this.receiptKey, required this.proof});

  final String serverId;
  final String key;
  final String ownerKey;
  final bool public;
  final String receiptKey;
  final MemberProof proof;

  Map<String, dynamic> toJson() => {
    'server_id': serverId,
    'key': key,
    'owner_key': ownerKey,
    'public': public,
    'receipt_key': receiptKey,
    'proof': proof.toJson(),
  };

  static ServerConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['server_id'];
    final key = json['key'];
    final ownerKey = json['owner_key'];
    final public = json['public'];
    final receiptKey = json['receipt_key'];
    final proof = MemberProof.fromJson(json['proof']);
    if (serverId is! String || key is! String || ownerKey is! String || public is! bool || receiptKey is! String || proof == null) return null;
    return ServerConfig(serverId: serverId, key: key, ownerKey: ownerKey, public: public, receiptKey: receiptKey, proof: proof);
  }
}

enum PostKind { text, edit, delete, react, profile, vote }

class ServerPost {
  const ServerPost({
    required this.id,
    required this.channel,
    required this.author,
    required this.seq,
    required this.kind,
    required this.at,
    this.text = '',
    this.attachment,
    this.replyTo = '',
    this.target = '',
    this.emoji = '',
    this.content,
    this.choices = const [],
    this.photo = '',
    this.notes,
  });

  final String id;
  final String channel;
  final String author;
  final int seq;
  final PostKind kind;
  final int at;
  final String text;
  final Attachment? attachment;
  final String replyTo;
  final String target;
  final String emoji;
  final MessageContent? content;
  final List<int> choices;
  final String photo;
  final MediaNotes? notes;

  static const maxText = 4000;
  static const maxEmoji = 16;
  static const maxPhoto = 24 << 10;
  static final _base64 = RegExp(r'^[A-Za-z0-9+/]*={0,2}$');

  ActivityContent? get activity => switch (content) {
    final ActivityContent activity => activity,
    _ => null,
  };

  static Map<String, dynamic> contentWire(MessageContent content) => switch (content) {
    final PollContent poll => poll.toWire(),
    _ => content.toJson(),
  };

  static MessageContent? _contentFrom(Object? json) => switch (MessageContent.fromJson(json)) {
    final PollContent poll => PollContent(question: poll.question, options: poll.options, multiple: poll.multiple),
    final LocationContent location when location.live => null,
    final content => content,
  };

  Map<String, dynamic> contentJson() => {
    'k': kind.name,
    't': at,
    if (text.isNotEmpty) 'x': text,
    if (attachment != null) 'f': attachment!.toJson(),
    if (replyTo.isNotEmpty) 'r': replyTo,
    if (target.isNotEmpty) 'o': target,
    if (emoji.isNotEmpty) 'e': emoji,
    if (content != null) 'g': contentWire(content!),
    if (kind == PostKind.vote) 'v': choices,
    if (photo.isNotEmpty) 'p': photo,
    if (notes != null && !notes!.empty) 'n': notes!.toJson(),
  };

  static ServerPost? fromContent(Object? json, {required String id, required String channel, required String author, required int seq}) {
    if (json is! Map) return null;
    final kind = PostKind.values.asNameMap()[json['k']];
    final at = json['t'];
    final text = json['x'] ?? '';
    final replyTo = json['r'] ?? '';
    final target = json['o'] ?? '';
    final emoji = json['e'] ?? '';
    if (kind == null || at is! int || text is! String || text.length > maxText || replyTo is! String || target is! String) return null;
    if (emoji is! String || emoji.length > maxEmoji) return null;
    final photo = json['p'] ?? '';
    if (photo is! String || photo.length > maxPhoto || (photo.isNotEmpty && (kind != PostKind.profile || !_base64.hasMatch(photo)))) return null;
    final rawAttachment = json['f'];
    final attachment = rawAttachment == null ? null : Attachment.fromJson(rawAttachment);
    if (rawAttachment != null && attachment == null) return null;
    final rawContent = json['g'];
    final content = rawContent == null ? null : _contentFrom(rawContent);
    if (rawContent != null && content == null) return null;
    final rawChoices = json['v'] ?? const [];
    if (rawChoices is! List || rawChoices.length > PollContent.maxOptions || rawChoices.any((choice) => choice is! int)) return null;
    return ServerPost(
      id: id,
      channel: channel,
      author: author,
      seq: seq,
      kind: kind,
      at: at,
      text: text,
      attachment: attachment,
      replyTo: replyTo,
      target: target,
      emoji: emoji,
      content: content,
      choices: rawChoices.cast<int>(),
      photo: photo,
      notes: json['n'] is Map ? MediaNotes.fromJson(json['n']) : null,
    );
  }
}

class ServerMessage {
  const ServerMessage({
    required this.post,
    this.text,
    this.attachment,
    this.content,
    this.notes = const MediaNotes(),
    this.edited = false,
    this.deleted = false,
    this.reactions = const {},
  });

  final ServerPost post;
  final String? text;
  final Attachment? attachment;
  final MessageContent? content;
  final MediaNotes notes;
  final bool edited;
  final bool deleted;
  final Map<String, Set<String>> reactions;

  String get id => post.id;

  ActivityContent? get activity => switch (content) {
    final ActivityContent activity => activity,
    _ => null,
  };

  String get author => post.author;

  int get at => post.at;
}

class ServerMember {
  const ServerMember({required this.userId, required this.publicKey, this.nickname = '', this.photo = '', this.online = false, this.owner = false});

  final String userId;
  final String publicKey;
  final String nickname;
  final String photo;
  final bool online;
  final bool owner;

  static const maxNickname = 40;

  Uint8List? get photoBytes => photoFrom(photo);

  String get displayName => nickname.isNotEmpty ? nickname : '#${userId.substring(0, userId.length < 6 ? userId.length : 6)}';
}
