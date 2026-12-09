import '../../../core/crypto/kdf.dart';
import '../../chat/models/attachment.dart';

enum StoryKind { text, image, video }

enum StoryAudience { friends, only, except }

class StoryView {
  const StoryView({required this.at, this.liked = false});

  final int at;
  final bool liked;

  StoryView copyWith({int? at, bool? liked}) => StoryView(at: at ?? this.at, liked: liked ?? this.liked);

  Map<String, dynamic> toJson() => {'at': at, if (liked) 'liked': true};

  static StoryView? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = json['at'];
    if (at is! int) return null;
    return StoryView(at: at, liked: json['liked'] == true);
  }
}

class Story {
  const Story({
    required this.id,
    required this.author,
    required this.kind,
    required this.createdAt,
    this.text = '',
    this.background = 0,
    this.font = 0,
    this.fontSize = 24,
    this.align = 0,
    this.filter = 0,
    this.fill = false,
    this.attachment,
    this.audience = const [],
    this.viewers = const {},
  });

  static const lifetime = Duration(hours: 24);
  static const maxText = 700;
  static const maxCaption = 300;
  static const maxVideoBytes = 32 << 20;
  static const maxVideoDuration = Duration(seconds: 60);
  static const maxPerAuthor = 30;
  static const minFontSize = 14.0;
  static const maxFontSize = 64.0;
  static final _idPattern = RegExp(r'^sty_[0-9a-f]{24}$');

  final String id;
  final String author;
  final StoryKind kind;
  final int createdAt;
  final String text;
  final int background;
  final int font;
  final double fontSize;
  final int align;
  final int filter;
  final bool fill;
  final Attachment? attachment;
  final List<String> audience;
  final Map<String, StoryView> viewers;

  int get expiresAt => createdAt + lifetime.inMilliseconds;

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(createdAt);

  bool expired(DateTime now) => now.millisecondsSinceEpoch >= expiresAt;

  int get likes => viewers.values.where((view) => view.liked).length;

  static String newId() => 'sty_${Kdf.randomBytes(12).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}';

  static bool isId(Object? id) => id is String && _idPattern.hasMatch(id);

  Story copyWith({List<String>? audience, Map<String, StoryView>? viewers}) => Story(
    id: id,
    author: author,
    kind: kind,
    createdAt: createdAt,
    text: text,
    background: background,
    font: font,
    fontSize: fontSize,
    align: align,
    filter: filter,
    fill: fill,
    attachment: attachment,
    audience: audience ?? this.audience,
    viewers: viewers ?? this.viewers,
  );

  Map<String, dynamic> toWire() => {
    'id': id,
    'author': author,
    'kind': kind.name,
    'created_at': createdAt,
    if (text.isNotEmpty) 'text': text,
    if (background != 0) 'background': background,
    if (font != 0) 'font': font,
    'font_size': fontSize,
    if (align != 0) 'align': align,
    if (filter != 0) 'filter': filter,
    if (fill) 'fill': true,
    if (attachment != null) 'attachment': attachment!.toJson(),
  };

  Map<String, dynamic> toJson() => {
    ...toWire(),
    if (audience.isNotEmpty) 'audience': audience,
    if (viewers.isNotEmpty) 'viewers': {for (final entry in viewers.entries) entry.key: entry.value.toJson()},
  };

  static Story? fromJson(Object? json, {DateTime? now}) {
    if (json is! Map) return null;
    final id = json['id'];
    final author = json['author'];
    final kind = StoryKind.values.asNameMap()[json['kind']];
    final createdAt = json['created_at'];
    final text = json['text'] ?? '';
    final fontSize = json['font_size'] ?? 24;
    int index(String key, int length) {
      final value = json[key];
      return value is int && value >= 0 && value < length ? value : 0;
    }

    if (!isId(id) || author is! String || author.isEmpty || author.length > 64 || kind == null || createdAt is! int || text is! String) return null;
    if (fontSize is! num || fontSize < minFontSize || fontSize > maxFontSize) return null;
    if (text.length > (kind == StoryKind.text ? maxText : maxCaption)) return null;
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    if (createdAt > at + const Duration(minutes: 10).inMilliseconds) return null;
    final attachment = json['attachment'] == null ? null : Attachment.fromJson(json['attachment']);
    switch (kind) {
      case StoryKind.text:
        if (text.trim().isEmpty || attachment != null) return null;
      case StoryKind.image:
        if (attachment == null || !attachment.isImage) return null;
      case StoryKind.video:
        if (attachment == null || !attachment.mime.startsWith('video/') || attachment.size > maxVideoBytes) return null;
    }
    final audience = json['audience'];
    final viewers = json['viewers'];
    return Story(
      id: id as String,
      author: author,
      kind: kind,
      createdAt: createdAt,
      text: text,
      background: index('background', 64),
      font: index('font', 16),
      fontSize: fontSize.toDouble(),
      align: index('align', 3),
      filter: index('filter', 16),
      fill: json['fill'] == true,
      attachment: attachment,
      audience: audience is List ? audience.whereType<String>().toSet().toList() : const [],
      viewers: {
        if (viewers is Map)
          for (final entry in viewers.entries)
            if (entry.key is String && StoryView.fromJson(entry.value) != null) entry.key as String: StoryView.fromJson(entry.value)!,
      },
    );
  }
}
