import '../../../core/i18n/translations.dart';

sealed class MessageContent {
  const MessageContent();

  Map<String, dynamic> toJson();

  String get preview;

  bool get needsImage => false;

  static MessageContent? fromJson(Object? json) {
    if (json is! Map) return null;
    return switch (json['type']) {
      'poll' => PollContent.fromJson(json),
      'contact' => ContactContent.fromJson(json),
      'location' => LocationContent.fromJson(json),
      'sticker' => StickerContent.fromJson(json),
      'gif' => GifContent.fromJson(json),
      'activity' => ActivityContent.fromJson(json),
      'server_invite' => ServerInviteContent.fromJson(json),
      _ => null,
    };
  }
}

class PollContent extends MessageContent {
  const PollContent({required this.question, required this.options, required this.multiple, this.votes = const {}});

  final String question;
  final List<String> options;
  final bool multiple;
  final Map<String, List<int>> votes;

  static const maxOptions = 10;
  static const maxQuestionLength = 300;
  static const maxOptionLength = 100;

  @override
  String get preview => '📊 $question';

  int votesFor(int option) => votes.values.where((choices) => choices.contains(option)).length;

  int get voters => votes.values.where((choices) => choices.isNotEmpty).length;

  int get totalVotes => votes.values.fold(0, (sum, choices) => sum + choices.length);

  List<int>? sanitize(Object? choices) {
    if (choices is! List) return null;
    final picked = choices.whereType<int>().where((index) => index >= 0 && index < options.length).toSet().toList()..sort();
    if (picked.length != choices.length) return null;
    if (!multiple && picked.length > 1) return null;
    return picked;
  }

  PollContent withVote(String userId, List<int> choices) {
    final next = {...votes};
    if (choices.isEmpty) {
      next.remove(userId);
    } else {
      next[userId] = choices;
    }
    return PollContent(question: question, options: options, multiple: multiple, votes: next);
  }

  @override
  Map<String, dynamic> toJson() => {'type': 'poll', 'question': question, 'options': options, 'multiple': multiple, if (votes.isNotEmpty) 'votes': votes};

  Map<String, dynamic> toWire() => {'type': 'poll', 'question': question, 'options': options, 'multiple': multiple};

  static PollContent? fromJson(Map<dynamic, dynamic> json) {
    final question = json['question'];
    final options = json['options'];
    final multiple = json['multiple'];
    if (question is! String || question.trim().isEmpty || question.length > maxQuestionLength || options is! List || multiple is! bool) return null;
    final texts = options.whereType<String>().map((option) => option.trim()).toList();
    if (texts.length != options.length || texts.length < 2 || texts.length > maxOptions || texts.any((text) => text.isEmpty || text.length > maxOptionLength)) {
      return null;
    }
    final poll = PollContent(question: question.trim(), options: texts, multiple: multiple);
    final votes = json['votes'];
    if (votes is! Map) return poll;
    return PollContent(
      question: poll.question,
      options: texts,
      multiple: multiple,
      votes: {
        for (final entry in votes.entries)
          if (entry.key is String)
            if (poll.sanitize(entry.value) case final choices? when choices.isNotEmpty) entry.key as String: choices,
      },
    );
  }
}

class ContactContent extends MessageContent {
  const ContactContent({required this.userId, required this.handle, required this.name});

  final String userId;
  final String handle;
  final String name;

  @override
  String get preview => '👤 $name';

  @override
  Map<String, dynamic> toJson() => {'type': 'contact', 'user_id': userId, 'handle': handle, 'name': name};

  static ContactContent? fromJson(Map<dynamic, dynamic> json) {
    final userId = json['user_id'];
    final handle = json['handle'];
    final name = json['name'];
    if (userId is! String || userId.isEmpty || userId.length > 64 || handle is! String || handle.isEmpty || handle.length > 80) return null;
    if (name is! String || name.length > 80) return null;
    return ContactContent(userId: userId, handle: handle, name: name.trim().isEmpty ? handle : name.trim());
  }
}

class LocationContent extends MessageContent {
  const LocationContent({
    required this.latitude,
    required this.longitude,
    required this.label,
    this.accuracy = 0,
    this.liveUntil = 0,
    this.updatedAt = 0,
    this.ended = false,
  });

  final double latitude;
  final double longitude;
  final String label;
  final double accuracy;
  final int liveUntil;
  final int updatedAt;
  final bool ended;

  static const maxLabelLength = 120;
  static const maxLive = Duration(hours: 8);

  bool get live => liveUntil > 0;

  bool liveAt(DateTime now) => live && !ended && now.millisecondsSinceEpoch < liveUntil;

  static bool validCoordinates(Object? latitude, Object? longitude) =>
      latitude is num && longitude is num && latitude.isFinite && longitude.isFinite && latitude.abs() <= 90 && longitude.abs() <= 180;

  LocationContent? updated({double? latitude, double? longitude, double? accuracy, required int at, bool end = false}) {
    if (!live || ended || at <= updatedAt) return null;
    if (!end && !validCoordinates(latitude, longitude)) return null;
    return LocationContent(
      latitude: end ? this.latitude : latitude!,
      longitude: end ? this.longitude : longitude!,
      label: label,
      accuracy: end ? this.accuracy : (accuracy ?? 0).clamp(0, 100000).toDouble(),
      liveUntil: liveUntil,
      updatedAt: at,
      ended: end,
    );
  }

  @override
  String get preview => '📍 $label';

  String get coordinates => '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  Uri get mapLink => Uri.https('www.openstreetmap.org', '/', {'mlat': '$latitude', 'mlon': '$longitude'}).replace(fragment: 'map=17/$latitude/$longitude');

  @override
  Map<String, dynamic> toJson() => {
    'type': 'location',
    'latitude': latitude,
    'longitude': longitude,
    'label': label,
    if (accuracy > 0) 'accuracy': accuracy,
    if (liveUntil > 0) 'live_until': liveUntil,
    if (updatedAt > 0) 'updated_at': updatedAt,
    if (ended) 'ended': true,
  };

  static LocationContent? fromJson(Map<dynamic, dynamic> json) {
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final label = json['label'];
    final accuracy = json['accuracy'] ?? 0;
    final liveUntil = json['live_until'] ?? 0;
    final updatedAt = json['updated_at'] ?? 0;
    final ended = json['ended'] ?? false;
    if (!validCoordinates(latitude, longitude) || label is! String || accuracy is! num || label.length > maxLabelLength) return null;
    if (liveUntil is! int || liveUntil < 0 || updatedAt is! int || updatedAt < 0 || ended is! bool) return null;
    return LocationContent(
      latitude: (latitude as num).toDouble(),
      longitude: (longitude as num).toDouble(),
      label: label.trim(),
      accuracy: accuracy.toDouble().clamp(0, 100000),
      liveUntil: liveUntil,
      updatedAt: updatedAt,
      ended: ended,
    );
  }
}

class StickerContent extends MessageContent {
  const StickerContent({this.builtin});

  final String? builtin;

  static final _builtinPattern = RegExp(r'^[a-z0-9_]{1,40}$');

  @override
  bool get needsImage => builtin == null;

  @override
  String get preview => '🏷️';

  @override
  Map<String, dynamic> toJson() => {'type': 'sticker', 'builtin': ?builtin};

  static StickerContent? fromJson(Map<dynamic, dynamic> json) {
    final builtin = json['builtin'];
    if (builtin == null) return const StickerContent();
    if (builtin is! String || !_builtinPattern.hasMatch(builtin)) return null;
    return StickerContent(builtin: builtin);
  }
}

class GifContent extends MessageContent {
  const GifContent({required this.title});

  final String title;

  static const maxTitleLength = 120;

  @override
  bool get needsImage => true;

  @override
  String get preview => 'GIF';

  @override
  Map<String, dynamic> toJson() => {'type': 'gif', 'title': title};

  static GifContent? fromJson(Map<dynamic, dynamic> json) {
    final title = json['title'] ?? '';
    if (title is! String) return null;
    final trimmed = title.trim();
    return GifContent(title: trimmed.length > maxTitleLength ? trimmed.substring(0, maxTitleLength) : trimmed);
  }
}

class ActivityContent extends MessageContent {
  const ActivityContent({required this.id, required this.kind, this.language = ''});

  final String id;
  final String kind;
  final String language;

  static final _idPattern = RegExp(r'^act_[0-9a-f]{24}$');
  static const kinds = {'ticTacToe', 'chess', 'checkers', 'word', 'whiteboard'};

  @override
  String get preview => '🎮 ${activityName(kind)}';

  @override
  Map<String, dynamic> toJson() => {'type': 'activity', 'id': id, 'kind': kind, if (language.isNotEmpty) 'language': language};

  static ActivityContent? fromJson(Map<dynamic, dynamic> json) {
    final id = json['id'];
    final kind = json['kind'];
    final language = json['language'] ?? '';
    if (id is! String || !_idPattern.hasMatch(id) || kind is! String || !kinds.contains(kind) || language is! String || language.length > 4) return null;
    return ActivityContent(id: id, kind: kind, language: language);
  }

  static String activityName(String kind) => switch (kind) {
    'ticTacToe' => tx(en: 'Tic-tac-toe', pt: 'Jogo da velha', es: 'Tres en raya'),
    'chess' => tx(en: 'Chess', pt: 'Xadrez', es: 'Ajedrez'),
    'checkers' => tx(en: 'Checkers', pt: 'Damas', es: 'Damas'),
    'word' => tx(en: 'Word of the day', pt: 'Termo', es: 'Palabra del día'),
    _ => tx(en: 'Whiteboard', pt: 'Quadro', es: 'Pizarra'),
  };
}

class ServerInviteContent extends MessageContent {
  const ServerInviteContent({required this.serverId, required this.serverName, required this.inviteUrl, this.description = '', this.icon = ''});

  final String serverId;
  final String serverName;
  final String inviteUrl;
  final String description;
  final String icon;

  @override
  String get preview => '📨 $serverName';

  @override
  Map<String, dynamic> toJson() => {
    'type': 'server_invite',
    'server_id': serverId,
    'server_name': serverName,
    'invite_url': inviteUrl,
    if (description.isNotEmpty) 'description': description,
    if (icon.isNotEmpty) 'icon': icon,
  };

  static ServerInviteContent? fromJson(Map<dynamic, dynamic> json) {
    final serverId = json['server_id'];
    final serverName = json['server_name'];
    final inviteUrl = json['invite_url'];
    final description = json['description'] as String? ?? '';
    final icon = json['icon'] as String? ?? '';
    if (serverId is! String || serverId.isEmpty || serverName is! String || serverName.isEmpty || inviteUrl is! String || inviteUrl.isEmpty) {
      return null;
    }
    return ServerInviteContent(serverId: serverId, serverName: serverName, inviteUrl: inviteUrl, description: description, icon: icon);
  }
}
