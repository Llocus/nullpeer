import 'dart:async';

enum EphemeralDuration {
  oneHour,
  twentyFourHours,
  sevenDays;

  Duration get duration => switch (this) {
    EphemeralDuration.oneHour => const Duration(hours: 1),
    EphemeralDuration.twentyFourHours => const Duration(hours: 24),
    EphemeralDuration.sevenDays => const Duration(days: 7),
  };

  String get label => switch (this) {
    EphemeralDuration.oneHour => '1 hour',
    EphemeralDuration.twentyFourHours => '24 hours',
    EphemeralDuration.sevenDays => '7 days',
  };
}

class EphemeralMessage {
  final String id;
  final String senderId;
  final String content;
  final DateTime sentAt;
  final EphemeralDuration duration;
  bool _read = false;
  bool _deleted = false;

  EphemeralMessage({required this.id, required this.senderId, required this.content, required this.sentAt, required this.duration});

  DateTime get expiresAt => sentAt.add(duration.duration);

  bool get isRead => _read;

  bool get isDeleted => _deleted;

  void markRead() {
    _read = true;
  }

  void delete() {
    _deleted = true;
  }

  bool shouldDelete(DateTime now) => _deleted || (isRead && now.isAfter(expiresAt));
}

abstract class EphemeralStore {
  Future<List<Map<String, dynamic>>> read();
  Future<void> write(List<Map<String, dynamic>> items);
}

class EphemeralTimerService {
  final EphemeralStore _store;
  final Map<String, EphemeralMessage> _messages = {};
  Timer? _cleanupTimer;

  EphemeralTimerService(this._store);

  List<EphemeralMessage> get messages => _messages.values.where((m) => !m.isDeleted).toList();

  EphemeralMessage? get(String id) => _messages[id];

  Future<void> load() async {
    try {
      final items = await _store.read();
      for (final item in items) {
        final msg = EphemeralMessage(
          id: item['id'] as String,
          senderId: item['sender_id'] as String,
          content: item['content'] as String,
          sentAt: DateTime.parse(item['sent_at'] as String),
          duration: EphemeralDuration.values[item['duration'] as int],
        );
        if (item['read'] == true) msg.markRead();
        _messages[msg.id] = msg;
      }
    } catch (_) {}
  }

  EphemeralMessage add({required String id, required String senderId, required String content, required EphemeralDuration duration, DateTime? sentAt}) {
    final msg = EphemeralMessage(id: id, senderId: senderId, content: content, sentAt: sentAt ?? DateTime.now(), duration: duration);
    _messages[id] = msg;
    _scheduleCleanup();
    return msg;
  }

  void markRead(String id) {
    final msg = _messages[id];
    if (msg != null) {
      msg.markRead();
      _scheduleCleanup();
    }
  }

  void delete(String id) {
    final msg = _messages[id];
    if (msg != null) {
      msg.delete();
      _save();
    }
  }

  int purgeExpired() {
    final now = DateTime.now();
    final expired = _messages.values.where((m) => m.shouldDelete(now)).toList();
    for (final msg in expired) {
      _messages.remove(msg.id);
    }
    if (expired.isNotEmpty) _save();
    return expired.length;
  }

  void start() {
    _cleanupTimer?.cancel();
    _cleanupTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      purgeExpired();
    });
  }

  void stop() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }

  void _scheduleCleanup() {
    _save();
  }

  Future<void> _save() async {
    try {
      await _store.write([
        for (final msg in _messages.values)
          if (!msg.isDeleted)
            {
              'id': msg.id,
              'sender_id': msg.senderId,
              'content': msg.content,
              'sent_at': msg.sentAt.toIso8601String(),
              'duration': msg.duration.index,
              'read': msg.isRead,
            },
      ]);
    } catch (_) {}
  }
}
