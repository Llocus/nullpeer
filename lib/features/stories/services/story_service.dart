import 'dart:async';

import '../../../core/storage/json_store.dart';
import '../../chat/models/attachment.dart';
import '../../chat/services/chat_service.dart';
import '../models/story.dart';

class StoryPrivacy {
  const StoryPrivacy({this.audience = StoryAudience.friends, this.people = const {}});

  final StoryAudience audience;
  final Set<String> people;

  Iterable<String> select(Iterable<String> friends) => switch (audience) {
    StoryAudience.friends => friends,
    StoryAudience.only => friends.where(people.contains),
    StoryAudience.except => friends.where((friend) => !people.contains(friend)),
  };

  Map<String, dynamic> toJson() => {'audience': audience.name, 'people': people.toList()};

  static StoryPrivacy fromJson(Object? json) {
    if (json is! Map) return const StoryPrivacy();
    final people = json['people'];
    return StoryPrivacy(
      audience: StoryAudience.values.asNameMap()[json['audience']] ?? StoryAudience.friends,
      people: people is List ? people.whereType<String>().toSet() : const {},
    );
  }
}

class StoryService {
  StoryService({required this.userId, required this.chat, required this.store, required this.isFriend, required this.friends, this.onRelease, this.onReceived});

  final String userId;
  final ChatService chat;
  final JsonStore store;
  final bool Function(String userId) isFriend;
  final Iterable<String> Function() friends;
  final Future<void> Function(Attachment attachment)? onRelease;
  final void Function(Story story)? onReceived;
  DateTime Function() now = DateTime.now;

  final List<Story> _mine = [];
  final Map<String, List<Story>> _others = {};
  final Set<String> _seen = {};
  final Set<String> _liked = {};
  StoryPrivacy _privacy = const StoryPrivacy();
  final _changes = StreamController<void>.broadcast();
  Timer? _persist;
  Timer? _expiry;

  Stream<void> get changes => _changes.stream;

  List<Story> get mine => List.unmodifiable(_mine);

  StoryPrivacy get privacy => _privacy;

  Map<String, List<Story>> get others => {
    for (final entry in _others.entries)
      if (isFriend(entry.key) && entry.value.isNotEmpty) entry.key: List.unmodifiable(entry.value),
  };

  bool seen(String storyId) => _seen.contains(storyId);

  bool liked(String storyId) => _liked.contains(storyId);

  bool unseen(String author) => (_others[author] ?? const []).any((story) => !_seen.contains(story.id));

  Set<String> get protectedBlobs => {
    for (final story in _mine) ?story.attachment?.blobId,
    for (final stories in _others.values)
      for (final story in stories) ?story.attachment?.blobId,
  };

  Future<void> start() async {
    final data = await store.load();
    final at = now();
    for (final item in data['mine'] as List? ?? const []) {
      final story = Story.fromJson(item, now: at);
      if (story != null && story.author == userId) _mine.add(story);
    }
    final others = data['others'];
    if (others is Map) {
      for (final entry in others.entries) {
        if (entry.key is! String || entry.value is! List) continue;
        _others[entry.key as String] = [
          for (final item in entry.value as List)
            if (Story.fromJson(item, now: at) case final story? when story.author == entry.key) story,
        ];
      }
    }
    _seen.addAll((data['seen'] as List? ?? const []).whereType<String>());
    _liked.addAll((data['liked'] as List? ?? const []).whereType<String>());
    _privacy = StoryPrivacy.fromJson(data['privacy']);
    chat
      ..handle('story_post', _receivePost)
      ..handle('story_delete', _receiveDelete)
      ..handle('story_view', _receiveView)
      ..handle('story_like', _receiveLike)
      ..handle('story_sync_request', _receiveSyncRequest);
    await expire();
    await requestSync();
    _expiry = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(expire()));
  }

  Map<String, dynamic> _snapshot() => {
    'mine': [for (final story in _mine) story.toJson()],
    'others': {
      for (final entry in _others.entries) entry.key: [for (final story in entry.value) story.toJson()],
    },
    'seen': _seen.toList(),
    'liked': _liked.toList(),
    'privacy': _privacy.toJson(),
  };

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
    _persist?.cancel();
    _persist = Timer(const Duration(milliseconds: 300), () => unawaited(flush()));
  }

  Future<void> flush() async {
    _persist?.cancel();
    _persist = null;
    await store.save(_snapshot());
  }

  void setPrivacy(StoryPrivacy privacy) {
    _privacy = privacy;
    _changed();
  }

  Future<void> requestSync() async {
    await chat.post(userId, 'story_sync_request', {}, copyToOwnDevices: true);
  }

  Future<void> _receiveSyncRequest(String sender, Map<String, dynamic> body, {required bool copy}) async {
    if (sender != userId) return;
    final at = now();
    for (final story in _mine) {
      if (!story.expired(at)) {
        await chat.post(userId, 'story_post', {'story': story.toJson(), 'expires_at': story.expiresAt}, copyToOwnDevices: true);
      }
    }
  }

  Future<Story?> publish(Story draft) async {
    if (_mine.length >= Story.maxPerAuthor) return null;
    final audience = _privacy.select(friends().where(isFriend)).toSet().toList()..sort();
    final story = draft.copyWith(audience: audience);
    _mine.add(story);
    _changed();
    await chat.post(userId, 'story_post', {'story': story.toJson(), 'expires_at': story.expiresAt}, copyToOwnDevices: true);
    for (final friend in audience) {
      await chat.post(friend, 'story_post', {'story': story.toWire(), 'expires_at': story.expiresAt});
    }
    return story;
  }

  Future<void> delete(String storyId) async {
    final index = _mine.indexWhere((story) => story.id == storyId);
    if (index < 0) return;
    final story = _mine.removeAt(index);
    _changed();
    final body = {'id': storyId, 'expires_at': story.expiresAt};
    await chat.post(userId, 'story_delete', body, copyToOwnDevices: true);
    for (final friend in story.audience) {
      await chat.post(friend, 'story_delete', body);
    }
    if (story.attachment case final attachment?) await onRelease?.call(attachment);
  }

  Future<void> view(Story story) async {
    if (story.author == userId || !_seen.add(story.id)) return;
    _changed();
    await chat.post(story.author, 'story_view', {'id': story.id, 'expires_at': story.expiresAt}, copyToOwnDevices: true);
  }

  Future<void> like(Story story, bool liked) async {
    if (story.author == userId || (liked ? !_liked.add(story.id) : !_liked.remove(story.id))) return;
    _seen.add(story.id);
    _changed();
    await chat.post(story.author, 'story_like', {'id': story.id, 'add': liked, 'expires_at': story.expiresAt}, copyToOwnDevices: true);
  }

  Future<int> expire() async {
    final at = now();
    final gone = <Story>[
      ..._mine.where((story) => story.expired(at)),
      for (final entry in _others.entries)
        for (final story in entry.value)
          if (story.expired(at)) story,
    ];
    if (gone.isEmpty) return 0;
    final ids = {for (final story in gone) story.id};
    _mine.removeWhere((story) => ids.contains(story.id));
    for (final stories in _others.values) {
      stories.removeWhere((story) => ids.contains(story.id));
    }
    _others.removeWhere((_, stories) => stories.isEmpty);
    final live = {
      for (final story in _mine) story.id,
      for (final stories in _others.values)
        for (final story in stories) story.id,
    };
    _seen.retainAll(live);
    _liked.retainAll(live);
    _changed();
    for (final story in gone) {
      if (story.attachment case final attachment?) await onRelease?.call(attachment);
    }
    return gone.length;
  }

  Future<void> _receivePost(String sender, Map<String, dynamic> body, {required bool copy}) async {
    final at = now();
    final story = Story.fromJson(body['story'], now: at);
    if (story == null || story.expired(at)) return;
    if (copy) {
      if (story.author != userId) return;
      final index = _mine.indexWhere((mine) => mine.id == story.id);
      if (index >= 0) {
        final existing = _mine[index];
        _mine[index] = existing.copyWith(viewers: {...existing.viewers, ...story.viewers});
      } else {
        _mine
          ..add(story)
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      }
      _changed();
      return;
    }
    if (story.author != sender || !isFriend(sender)) return;
    final list = _others.putIfAbsent(sender, () => []);
    if (list.any((known) => known.id == story.id)) return;
    list
      ..add(story.copyWith(audience: const [], viewers: const {}))
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    if (list.length > Story.maxPerAuthor) list.removeRange(0, list.length - Story.maxPerAuthor);
    _changed();
    onReceived?.call(story);
  }

  Future<void> _receiveDelete(String sender, Map<String, dynamic> body, {required bool copy}) async {
    final id = body['id'];
    if (!Story.isId(id)) return;
    final list = copy ? _mine : _others[sender];
    if (list == null) return;
    final index = list.indexWhere((story) => story.id == id);
    if (index < 0) return;
    final story = list.removeAt(index);
    _seen.remove(id);
    _liked.remove(id);
    _changed();
    if (story.attachment case final attachment?) await onRelease?.call(attachment);
  }

  void _record(String viewer, String id, StoryView Function(StoryView? current) change) {
    final index = _mine.indexWhere((story) => story.id == id);
    if (index < 0) return;
    final story = _mine[index];
    if (!story.audience.contains(viewer)) return;
    _mine[index] = story.copyWith(viewers: {...story.viewers, viewer: change(story.viewers[viewer])});
    _changed();
  }

  Future<void> _receiveView(String sender, Map<String, dynamic> body, {required bool copy}) async {
    final id = body['id'];
    if (!Story.isId(id)) return;
    if (copy) {
      if (_seen.add(id as String)) _changed();
      return;
    }
    final at = now().millisecondsSinceEpoch;
    _record(sender, id as String, (current) => current ?? StoryView(at: at));
  }

  Future<void> _receiveLike(String sender, Map<String, dynamic> body, {required bool copy}) async {
    final id = body['id'];
    final add = body['add'];
    if (!Story.isId(id) || add is! bool) return;
    if (copy) {
      final changed = add ? _liked.add(id as String) : _liked.remove(id);
      _seen.add(id as String);
      if (changed) _changed();
      return;
    }
    final at = now().millisecondsSinceEpoch;
    _record(sender, id as String, (current) => (current ?? StoryView(at: at)).copyWith(liked: add));
  }

  Future<void> dispose() async {
    _expiry?.cancel();
    if (_persist != null) await flush();
    await _changes.close();
  }
}
