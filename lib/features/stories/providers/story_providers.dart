import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/models/attachment.dart';
import '../../chat/providers/chat_providers.dart';
import '../../chat/providers/friends_providers.dart';
import '../../chat/services/media_service.dart';
import '../models/story.dart';
import '../services/story_service.dart';
import '../../../core/time/network_clock.dart';

class StoryState {
  const StoryState({this.mine = const [], this.others = const {}, this.seen = const {}, this.liked = const {}, this.privacy = const StoryPrivacy()});

  final List<Story> mine;
  final Map<String, List<Story>> others;
  final Set<String> seen;
  final Set<String> liked;
  final StoryPrivacy privacy;

  bool unseen(String author) => (others[author] ?? const []).any((story) => !seen.contains(story.id));

  List<String> get authors {
    final list = others.keys.toList();
    int latest(String author) => others[author]!.last.createdAt;
    list.sort((a, b) {
      final fresh = (unseen(b) ? 1 : 0).compareTo(unseen(a) ? 1 : 0);
      return fresh != 0 ? fresh : latest(b).compareTo(latest(a));
    });
    return list;
  }
}

class StoryController extends Notifier<StoryState> {
  StoryService? _service;
  StreamSubscription<void>? _changes;

  @override
  StoryState build() {
    final chat = ref.read(chatControllerProvider.notifier);
    final services = chat.storyServices.listen(_attach);
    ref.listen(friendsProvider.select((friends) => friends.accepted.length), (_, _) => _publish());
    ref.onDispose(() {
      services.cancel();
      _changes?.cancel();
    });
    _service = chat.storyService;
    _changes = _service?.changes.listen((_) => _publish());
    return _snapshot();
  }

  void _attach(StoryService? service) {
    _changes?.cancel();
    _service = service;
    _changes = service?.changes.listen((_) => _publish());
    _publish();
  }

  StoryState _snapshot() {
    final service = _service;
    if (service == null) return const StoryState();
    final others = service.others;
    return StoryState(
      mine: service.mine,
      others: others,
      seen: {
        for (final stories in others.values)
          for (final story in stories)
            if (service.seen(story.id)) story.id,
      },
      liked: {
        for (final stories in others.values)
          for (final story in stories)
            if (service.liked(story.id)) story.id,
      },
      privacy: service.privacy,
    );
  }

  void _publish() => state = _snapshot();

  Future<Story?> publish(Story draft, {PreparedFile? file}) async {
    final service = _service;
    if (service == null) return null;
    Attachment? attachment;
    if (file != null) attachment = await ref.read(mediaServiceProvider).upload(file, allowStreaming: false);
    return service.publish(
      Story(
        id: Story.newId(),
        author: service.userId,
        kind: draft.kind,
        createdAt: NetworkClock.now().millisecondsSinceEpoch,
        text: draft.text,
        background: draft.background,
        font: draft.font,
        fontSize: draft.fontSize,
        align: draft.align,
        filter: draft.filter,
        fill: draft.fill,
        attachment: attachment,
      ),
    );
  }

  Future<void> delete(String storyId) async => _service?.delete(storyId);

  Future<void> view(Story story) async => _service?.view(story);

  Future<void> like(Story story, bool liked) async => _service?.like(story, liked);

  void setPrivacy(StoryPrivacy privacy) => _service?.setPrivacy(privacy);
}

final storyControllerProvider = NotifierProvider<StoryController, StoryState>(StoryController.new);
