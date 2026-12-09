class Mute {
  const Mute({required this.messages, required this.calls, this.until = 0});

  final bool messages;
  final bool calls;
  final int until;

  static const durations = <Duration?>[Duration(hours: 1), Duration(hours: 8), Duration(days: 7), null];

  bool activeAt(DateTime now) => (messages || calls) && (until == 0 || until > now.millisecondsSinceEpoch);

  Map<String, dynamic> toJson() => {'messages': messages, 'calls': calls, if (until > 0) 'until': until};

  static Mute? fromJson(Object? json) {
    if (json is! Map) return null;
    final messages = json['messages'];
    final calls = json['calls'];
    final until = json['until'] ?? 0;
    if (messages is! bool || calls is! bool || until is! int || until < 0 || (!messages && !calls)) return null;
    return Mute(messages: messages, calls: calls, until: until);
  }
}

abstract final class Nickname {
  static const maxLength = 40;

  static final _invisible = RegExp(r'[\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]', unicode: true);

  static String clean(String value) {
    final text = value.replaceAll(_invisible, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = text.runes;
    return runes.length > maxLength ? String.fromCharCodes(runes.take(maxLength)).trim() : text;
  }
}
