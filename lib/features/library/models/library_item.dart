import '../../chat/models/attachment.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/models/message_content.dart';

enum MediaKind { image, video, audio, document, other }

enum LibraryOrder { newest, name, size }

MediaKind mediaKindOf(Attachment attachment) {
  if (attachment.isImage || attachment.mime.startsWith('image/')) return MediaKind.image;
  if (attachment.mime.startsWith('video/')) return MediaKind.video;
  if (attachment.isAudio || attachment.mime.startsWith('audio/')) return MediaKind.audio;
  final name = attachment.name.toLowerCase();
  const documents = ['.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt', '.odt', '.ods', '.rtf', '.csv', '.md'];
  if (documents.any(name.endsWith)) return MediaKind.document;
  return MediaKind.other;
}

class MediaNotes {
  const MediaNotes({this.name = '', this.description = '', this.category = '', this.tags = const []});

  final String name;
  final String description;
  final String category;
  final List<String> tags;

  static const maxName = 120;
  static const maxDescription = 1000;
  static const maxCategory = 40;
  static const maxTags = 12;
  static const maxTag = 30;

  bool get empty => name.isEmpty && description.isEmpty && category.isEmpty && tags.isEmpty;

  static String _clean(Object? value, int limit) {
    if (value is! String) return '';
    final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > limit ? clean.substring(0, limit).trim() : clean;
  }

  static List<String> cleanTags(Object? value) {
    if (value is! List) return const [];
    final tags = <String>[];
    for (final item in value) {
      final tag = _clean(item, maxTag).toLowerCase().replaceAll('#', '');
      if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
      if (tags.length >= maxTags) break;
    }
    return tags;
  }

  factory MediaNotes.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return MediaNotes(
      name: _clean(map['n'], maxName),
      description: _clean(map['d'], maxDescription),
      category: _clean(map['c'], maxCategory),
      tags: cleanTags(map['t']),
    );
  }

  factory MediaNotes.of({String name = '', String description = '', String category = '', List<String> tags = const []}) =>
      MediaNotes.fromJson({'n': name, 'd': description, 'c': category, 't': tags});

  Map<String, dynamic> toJson() => {
    if (name.isNotEmpty) 'n': name,
    if (description.isNotEmpty) 'd': description,
    if (category.isNotEmpty) 'c': category,
    if (tags.isNotEmpty) 't': tags,
  };
}

class LibraryItem {
  const LibraryItem({required this.attachment, required this.conversation, required this.message, required this.notes, required this.stored});

  final Attachment attachment;
  final String conversation;
  final ChatMessage message;
  final MediaNotes notes;
  final bool stored;

  MediaKind get kind => mediaKindOf(attachment);

  String get name => notes.name.isNotEmpty ? notes.name : attachment.name;

  int get at => message.sentAt;
}

String normalizeSearch(String value) {
  const from = 'áàâãäåçéèêëíìîïñóòôõöúùûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final index = from.indexOf(char);
    buffer.write(index >= 0 ? to[index] : char);
  }
  return buffer.toString();
}

class LibraryFilter {
  const LibraryFilter({this.query = '', this.kind, this.category, this.tag, this.order = LibraryOrder.newest, this.ascending = false, this.storedOnly = true});

  final String query;
  final MediaKind? kind;
  final String? category;
  final String? tag;
  final LibraryOrder order;
  final bool ascending;
  final bool storedOnly;

  bool get narrowed => query.isNotEmpty || kind != null || category != null || tag != null;

  LibraryFilter copyWith({
    String? query,
    MediaKind? kind,
    bool clearKind = false,
    String? category,
    bool clearCategory = false,
    String? tag,
    bool clearTag = false,
    LibraryOrder? order,
    bool? ascending,
    bool? storedOnly,
  }) => LibraryFilter(
    query: query ?? this.query,
    kind: clearKind ? null : kind ?? this.kind,
    category: clearCategory ? null : category ?? this.category,
    tag: clearTag ? null : tag ?? this.tag,
    order: order ?? this.order,
    ascending: ascending ?? this.ascending,
    storedOnly: storedOnly ?? this.storedOnly,
  );

  List<LibraryItem> apply(List<LibraryItem> items, String Function(String conversation) conversationName) {
    final words = normalizeSearch(query).split(' ').where((word) => word.isNotEmpty).toList();
    final result = [
      for (final item in items)
        if ((!storedOnly || item.stored) &&
            (kind == null || item.kind == kind) &&
            (category == null || item.notes.category == category) &&
            (tag == null || item.notes.tags.contains(tag)) &&
            words.every(
              (word) => normalizeSearch(
                [
                  item.name,
                  item.attachment.name,
                  item.notes.description,
                  item.notes.category,
                  ...item.notes.tags,
                  item.message.text,
                  conversationName(item.conversation),
                ].join(' '),
              ).contains(word),
            ))
          item,
    ];
    int compare(LibraryItem a, LibraryItem b) => switch (order) {
      LibraryOrder.newest => a.at.compareTo(b.at),
      LibraryOrder.name => normalizeSearch(a.name).compareTo(normalizeSearch(b.name)),
      LibraryOrder.size => a.attachment.size.compareTo(b.attachment.size),
    };
    result.sort((a, b) => ascending ? compare(a, b) : compare(b, a));
    return result;
  }
}

List<LibraryItem> collectLibrary(Map<String, List<ChatMessage>> conversations, Map<String, MediaNotes> notes, Set<String> stored) {
  final items = <String, LibraryItem>{};
  for (final entry in conversations.entries) {
    for (final message in entry.value) {
      final attachment = message.attachment;
      if (attachment == null || message.deleted || message.viewOnce || message.content is StickerContent || message.content is GifContent) continue;
      final known = items[attachment.blobId];
      if (known != null && known.at >= message.sentAt) continue;
      items[attachment.blobId] = LibraryItem(
        attachment: attachment,
        conversation: entry.key,
        message: message,
        notes: notes[attachment.blobId] ?? const MediaNotes(),
        stored: stored.contains(attachment.blobId),
      );
    }
  }
  return items.values.toList();
}
