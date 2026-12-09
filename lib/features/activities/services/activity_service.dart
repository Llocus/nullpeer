import 'dart:async';

import '../../../core/crypto/kdf.dart';
import '../../../core/storage/json_store.dart';
import '../../chat/models/message_content.dart';
import '../../chat/services/chat_service.dart';
import '../../groups/models/group_state.dart';
import '../games/activity_rules.dart';
import '../games/word_game.dart';

enum ActivityStatus { joining, active, ended }

class ActivitySession {
  ActivitySession({
    required this.id,
    required this.type,
    required this.host,
    required this.conversation,
    required this.state,
    required this.updatedAt,
    this.rev = 0,
    this.status = ActivityStatus.active,
    Set<String>? players,
    List<String>? guesses,
  }) : players = players ?? {},
       guesses = guesses ?? [];

  final String id;
  final ActivityType type;
  final String host;
  final String conversation;
  GameState? state;
  int rev;
  ActivityStatus status;
  int updatedAt;
  final Set<String> players;
  final List<String> guesses;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'host': host,
    'conversation': conversation,
    'state': ?state,
    'rev': rev,
    'status': status.name,
    'updated': updatedAt,
    'players': players.toList(),
    if (guesses.isNotEmpty) 'guesses': guesses,
  };

  static ActivitySession? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final type = activityTypeOf(json['type']);
    final host = json['host'];
    final conversation = json['conversation'];
    final rev = json['rev'];
    final status = ActivityStatus.values.asNameMap()[json['status']];
    final updated = json['updated'];
    final state = json['state'];
    if (id is! String || type == null || host is! String || conversation is! String || rev is! int || status == null || updated is! int) return null;
    if (state != null && !saneState(type, state)) return null;
    return ActivitySession(
      id: id,
      type: type,
      host: host,
      conversation: conversation,
      state: state == null ? null : Map<String, dynamic>.from(state as Map),
      rev: rev,
      status: status,
      updatedAt: updated,
      players: (json['players'] as List? ?? const []).whereType<String>().toSet(),
      guesses: (json['guesses'] as List? ?? const []).whereType<String>().take(6).toList(),
    );
  }
}

class ActivityService {
  ActivityService({required this.userId, required this.chat, required this.store});

  final String userId;
  final ChatService chat;
  final JsonStore store;
  DateTime Function() now = DateTime.now;
  bool Function(String conversation, String user)? externalMember;

  static const externalPrefix = 'srv:';

  static bool isExternal(String conversation) => conversation.startsWith(externalPrefix);

  static const lifetime = Duration(days: 2);
  static const maxSessions = 50;
  static final _idPattern = RegExp(r'^act_[0-9a-f]{24}$');

  final Map<String, ActivitySession> _sessions = {};
  final _changes = StreamController<void>.broadcast();
  Timer? _persist;

  Stream<void> get changes => _changes.stream;

  ActivitySession? session(String id) => _sessions[id];

  List<ActivitySession> get sessions => List.unmodifiable(_sessions.values);

  static String newId() => 'act_${Kdf.randomBytes(12).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join()}';

  Future<void> start() async {
    final data = await store.load();
    for (final item in data['sessions'] as List? ?? const []) {
      if (ActivitySession.fromJson(item) case final session?) _sessions[session.id] = session;
    }
    chat.handle('activity', _receive);
    _prune();
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
    _persist?.cancel();
    _persist = Timer(const Duration(milliseconds: 400), () => unawaited(flush()));
  }

  Future<void> flush() async {
    _persist?.cancel();
    _persist = null;
    await store.save({
      'sessions': [for (final session in _sessions.values) session.toJson()],
    });
  }

  void _prune() {
    final cutoff = now().subtract(lifetime).millisecondsSinceEpoch;
    _sessions.removeWhere((_, session) => session.updatedAt < cutoff);
    if (_sessions.length > maxSessions) {
      final ordered = _sessions.values.toList()..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      for (final session in ordered.take(_sessions.length - maxSessions)) {
        _sessions.remove(session.id);
      }
    }
  }

  bool _member(String conversation, String user) {
    if (isExternal(conversation)) return externalMember?.call(conversation, user) ?? false;
    return GroupState.isGroupId(conversation) ? chat.recipientsOf(conversation).contains(user) : conversation == user;
  }

  Future<ActivitySession?> create(String conversation, ActivityType type, {String language = ''}) async {
    if (isExternal(conversation)) return null;
    final session = await open(conversation, type, language: language);
    if (session == null) return null;
    await chat.send(
      conversation,
      '',
      content: ActivityContent(id: session.id, kind: type.name, language: language),
    );
    return session;
  }

  Future<ActivitySession?> open(String conversation, ActivityType type, {String language = ''}) async {
    if (conversation == userId) return null;
    if (isExternal(conversation) ? !(externalMember?.call(conversation, userId) ?? false) : chat.recipientsOf(conversation).isEmpty) return null;
    final state = initialState(type, userId, options: {if (language.isNotEmpty) 'language': language});
    if (state == null) return null;
    final session = ActivitySession(
      id: newId(),
      type: type,
      host: userId,
      conversation: conversation,
      state: state,
      updatedAt: now().millisecondsSinceEpoch,
      players: {userId},
    );
    _sessions[session.id] = session;
    _prune();
    _changed();
    return session;
  }

  Future<void> join(ActivityContent content, {required String host, required String conversation}) async {
    final type = activityTypeOf(content.kind);
    if (type == null || !_idPattern.hasMatch(content.id)) return;
    final known = _sessions[content.id];
    if (known != null) {
      if (known.host != userId && known.status != ActivityStatus.ended) {
        await _send(known.host, {'k': 'join', 'id': known.id, 'conversation': _conversationFor(known)});
      }
      return;
    }
    if (host == userId) return;
    final session = ActivitySession(
      id: content.id,
      type: type,
      host: host,
      conversation: conversation,
      state: null,
      status: ActivityStatus.joining,
      updatedAt: now().millisecondsSinceEpoch,
    );
    _sessions[session.id] = session;
    _changed();
    await _send(host, {'k': 'join', 'id': session.id, 'conversation': _conversationFor(session)});
  }

  String _conversationFor(ActivitySession session) =>
      GroupState.isGroupId(session.conversation) || isExternal(session.conversation) ? session.conversation : '';

  Future<bool> act(String id, Map<String, dynamic> action) async {
    final session = _sessions[id];
    if (session == null || session.status == ActivityStatus.ended || session.state == null) return false;
    if (session.host == userId) return _apply(session, userId, action);
    session.updatedAt = now().millisecondsSinceEpoch;
    return _send(session.host, {'k': 'act', 'id': id, 'action': action});
  }

  static String? answerOf(ActivitySession session) {
    final state = session.state;
    if (session.type != ActivityType.word || state == null) return null;
    return wordOfTheDay(state['language'] as String, state['day'] as int);
  }

  Future<bool> guess(String id, String word) async {
    final session = _sessions[id];
    final answer = session == null ? null : answerOf(session);
    if (session == null || answer == null || session.guesses.length >= wordAttempts) return false;
    if (session.guesses.isNotEmpty && session.guesses.last == normalizeGuess(answer)) return false;
    final normal = normalizeGuess(word);
    if (normal == null) return false;
    session.guesses.add(normal);
    _changed();
    return act(id, {'t': 'pattern', 'pattern': patternOf(scoreGuess(normal, answer))});
  }

  Future<void> leave(String id) async {
    final session = _sessions[id];
    if (session == null) return;
    if (session.host == userId) {
      session.status = ActivityStatus.ended;
      for (final player in session.players.where((player) => player != userId)) {
        await _send(player, {'k': 'end', 'id': id});
      }
    } else {
      session.status = ActivityStatus.ended;
      await _send(session.host, {'k': 'leave', 'id': id});
    }
    _changed();
  }

  Future<void> peerReady(String user) async {
    for (final session in _sessions.values.toList()) {
      if (session.status == ActivityStatus.ended) continue;
      if (session.host == user && session.host != userId) {
        await _send(user, {'k': 'join', 'id': session.id, 'conversation': _conversationFor(session)});
      } else if (session.host == userId && session.players.contains(user)) {
        await _sendState(session, user);
      }
    }
  }

  Future<bool> _apply(ActivitySession session, String who, Map<String, dynamic> action) async {
    final current = session.state;
    if (current == null) return false;
    final next = applyAction(session.type, current, who, action);
    if (next == null) return false;
    session
      ..state = next
      ..rev += 1
      ..updatedAt = now().millisecondsSinceEpoch;
    _changed();
    for (final player in session.players.where((player) => player != userId)) {
      await _sendState(session, player);
    }
    return true;
  }

  Future<bool> _send(String user, Map<String, dynamic> body) async {
    final sent = await chat.sendLive(user, 'activity', body);
    if (!sent) chat.reachAll([user]);
    return sent;
  }

  Future<void> _sendState(ActivitySession session, String user) => _send(user, {
    'k': 'state',
    'id': session.id,
    'type': session.type.name,
    'rev': session.rev,
    'state': session.state,
    'ended': session.status == ActivityStatus.ended,
  });

  Future<void> _receive(String sender, Map<String, dynamic> body, {required bool copy}) async {
    final id = body['id'];
    if (copy || sender == userId || id is! String || !_idPattern.hasMatch(id)) return;
    final session = _sessions[id];
    switch (body['k']) {
      case 'join':
        if (session == null) {
          final id = body['id'];
          if (id is String && id.length <= 64) await _send(sender, {'k': 'end', 'id': id});
          return;
        }
        if (session.host != userId) return;
        final conversation = body['conversation'];
        if (conversation != _conversationFor(session) || !_member(session.conversation, sender)) return;
        if (session.players.add(sender)) _changed();
        await _sendState(session, sender);
      case 'act':
        final action = body['action'];
        if (session == null || session.host != userId || session.status == ActivityStatus.ended || action is! Map) return;
        if (!session.players.contains(sender) || !_member(session.conversation, sender)) return;
        if (!await _apply(session, sender, Map<String, dynamic>.from(action))) await _sendState(session, sender);
      case 'leave':
        if (session == null || session.host != userId || !session.players.remove(sender)) return;
        _changed();
      case 'state':
        final rev = body['rev'];
        final state = body['state'];
        if (session == null || session.host != sender || rev is! int || rev < session.rev || !saneState(session.type, state)) return;
        if (body['type'] != session.type.name) return;
        session
          ..state = Map<String, dynamic>.from(state as Map)
          ..rev = rev
          ..status = body['ended'] == true ? ActivityStatus.ended : ActivityStatus.active
          ..updatedAt = now().millisecondsSinceEpoch;
        _changed();
      case 'end':
        if (session == null || session.host != sender) return;
        session.status = ActivityStatus.ended;
        _changed();
    }
  }

  Future<void> dispose() async {
    if (_persist != null) await flush();
    await _changes.close();
  }
}
