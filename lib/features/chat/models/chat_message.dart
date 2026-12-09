import 'attachment.dart';
import 'message_content.dart';

enum DeliveryStatus { pending, sent, delivered, read, failed }

class ReplyReference {
  const ReplyReference({required this.messageId, required this.senderId, required this.snippet});

  final String messageId;
  final String senderId;
  final String snippet;

  static const maxSnippet = 160;

  Map<String, dynamic> toJson() => {'id': messageId, 'sender_id': senderId, 'snippet': snippet};

  static ReplyReference? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final sender = json['sender_id'];
    final snippet = json['snippet'];
    if (id is! String || id.isEmpty || id.length > 64 || sender is! String || sender.length > 64 || snippet is! String) return null;
    return ReplyReference(messageId: id, senderId: sender, snippet: snippet.length > maxSnippet ? snippet.substring(0, maxSnippet) : snippet);
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.sentAt,
    required this.senderId,
    this.status = DeliveryStatus.delivered,
    this.attachment,
    this.replyTo,
    this.reactions = const {},
    this.editedAt = 0,
    this.deleted = false,
    this.forwarded = false,
    this.viewOnce = false,
    this.viewed = false,
    this.content,
  });

  final String id;
  final String text;
  final int sentAt;
  final String senderId;
  final DeliveryStatus status;
  final Attachment? attachment;
  final ReplyReference? replyTo;
  final Map<String, List<String>> reactions;
  final int editedAt;
  final bool deleted;
  final bool forwarded;
  final bool viewOnce;
  final bool viewed;
  final MessageContent? content;

  static const maxReactionLength = 16;

  bool isMine(String localUserId) => senderId == localUserId;

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(sentAt);

  bool get edited => editedAt > 0;

  String get preview {
    if (viewOnce) return '👁';
    if (content != null) return content!.preview;
    if (text.isNotEmpty) return text;
    return switch (attachment?.kind) {
      null => '',
      _ when attachment!.isImage => '📷',
      _ when attachment!.isAudio => '🎤',
      _ => '📄 ${attachment!.name}',
    };
  }

  ChatMessage copyWith({
    String? text,
    DeliveryStatus? status,
    Map<String, List<String>>? reactions,
    int? editedAt,
    bool? deleted,
    bool? viewed,
    MessageContent? content,
  }) {
    final strip = deleted == true || viewed == true;
    return ChatMessage(
      id: id,
      text: strip ? '' : (text ?? this.text),
      sentAt: sentAt,
      senderId: senderId,
      status: status ?? this.status,
      attachment: strip ? null : attachment,
      replyTo: strip ? null : replyTo,
      reactions: deleted == true ? const {} : (reactions ?? this.reactions),
      editedAt: editedAt ?? this.editedAt,
      deleted: deleted ?? this.deleted,
      forwarded: forwarded,
      viewOnce: viewOnce,
      viewed: viewed ?? this.viewed,
      content: strip ? null : (content ?? this.content),
    );
  }

  ChatMessage withStatus(DeliveryStatus value) => copyWith(status: value);

  ChatMessage toggleReaction(String emoji, String userId, bool add) {
    final next = {
      for (final entry in reactions.entries) entry.key: [...entry.value],
    };
    for (final users in next.values) {
      users.remove(userId);
    }
    if (add) next.putIfAbsent(emoji, () => []).add(userId);
    next.removeWhere((_, users) => users.isEmpty);
    return copyWith(reactions: next);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'sent_at': sentAt,
    'sender_id': senderId,
    'status': status.name,
    if (attachment != null) 'attachment': attachment!.toJson(),
    if (replyTo != null) 'reply_to': replyTo!.toJson(),
    if (reactions.isNotEmpty) 'reactions': reactions,
    if (editedAt > 0) 'edited_at': editedAt,
    if (deleted) 'deleted': true,
    if (forwarded) 'forwarded': true,
    if (viewOnce) 'view_once': true,
    if (viewed) 'viewed': true,
    if (content != null) 'content': content!.toJson(),
  };

  static Map<String, List<String>> _reactions(Object? json) {
    if (json is! Map) return const {};
    return {
      for (final entry in json.entries)
        if (entry.key is String && (entry.key as String).length <= maxReactionLength && entry.value is List)
          entry.key as String: (entry.value as List).whereType<String>().toSet().toList(),
    }..removeWhere((_, users) => users.isEmpty);
  }

  static ChatMessage? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final text = json['text'];
    final sentAt = json['sent_at'];
    final senderId = json['sender_id'];
    if (id is! String || id.isEmpty || text is! String || sentAt is! num || senderId is! String) return null;
    final editedAt = json['edited_at'];
    return ChatMessage(
      id: id,
      text: text,
      sentAt: sentAt.toInt(),
      senderId: senderId,
      status: DeliveryStatus.values.asNameMap()[json['status']] ?? DeliveryStatus.delivered,
      attachment: Attachment.fromJson(json['attachment']),
      replyTo: ReplyReference.fromJson(json['reply_to']),
      reactions: _reactions(json['reactions']),
      editedAt: editedAt is num ? editedAt.toInt() : 0,
      deleted: json['deleted'] == true,
      forwarded: json['forwarded'] == true,
      viewOnce: json['view_once'] == true,
      viewed: json['viewed'] == true,
      content: MessageContent.fromJson(json['content']),
    );
  }
}
