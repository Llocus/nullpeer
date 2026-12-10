import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/profile/profile_providers.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:nullpeer/features/stories/models/story.dart';
import 'package:nullpeer/features/stories/providers/story_providers.dart';
import 'package:nullpeer/features/stories/services/story_service.dart';
import 'package:nullpeer/features/stories/widgets/story_bar.dart';
import 'package:nullpeer/features/stories/widgets/story_composer.dart';
import 'package:nullpeer/features/stories/widgets/story_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, FakeChat, FakeFriends, FakeNotes, FakeProfile, session;

final now = DateTime.now().millisecondsSinceEpoch;

Story text(String id, String author, String value) =>
    Story(id: 'sty_${id.padLeft(24, '0')}', author: author, kind: StoryKind.text, createdAt: now - 60000, text: value);

class FakeStories extends StoryController {
  FakeStories(this.initial);

  final StoryState initial;
  final published = <Story>[];
  final viewed = <String>[];
  final likes = <(String, bool)>[];

  @override
  StoryState build() => initial;

  @override
  Future<Story?> publish(Story draft, {PreparedFile? file}) async {
    published.add(draft);
    return draft;
  }

  @override
  Future<void> view(Story story) async {
    viewed.add(story.id);
    state = StoryState(mine: state.mine, others: state.others, seen: {...state.seen, story.id}, liked: state.liked);
  }

  @override
  Future<void> like(Story story, bool liked) async {
    likes.add((story.id, liked));
    state = StoryState(mine: state.mine, others: state.others, seen: state.seen, liked: liked ? {...state.liked, story.id} : {});
  }
}

class ReplyChat extends FakeChat {
  final replies = <(String, String, ReplyReference?)>[];

  @override
  Future<void> send(String peerId, String text, {Attachment? attachment, ReplyReference? replyTo, bool viewOnce = false}) async =>
      replies.add((peerId, text, replyTo));
}

late AppPreferences preferences;

Widget wrap(Widget child, FakeStories stories, {FakeChat? chat}) => ProviderScope(
  overrides: [
    appPreferencesProvider.overrideWithValue(preferences),
    ownProfileProvider.overrideWith(FakeProfile.new),
    authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
    chatControllerProvider.overrideWith(() => chat ?? FakeChat()),
    friendsProvider.overrideWith(FakeFriends.new),
    savedNotesProvider.overrideWith(FakeNotes.new),
    storyControllerProvider.overrideWith(() => stories),
  ],
  child: MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(body: child),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  testWidgets('the status tile counts new stories and the bar opens them', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stories = FakeStories(
      StoryState(
        others: {
          'bob': [text('1', 'bob', 'first'), text('2', 'bob', 'second')],
        },
      ),
    );
    final chat = ReplyChat();
    var open = false;
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              StatusTile(expanded: open, onToggle: () => setState(() => open = !open)),
              if (open) const StoryBar(),
            ],
          ),
        ),
        stories,
        chat: chat,
      ),
    );
    expect(find.text('1 new'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stories_toggle')));
    await tester.pump();
    expect(find.text('Create story'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('story_bob')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('first'), findsOneWidget);
    expect(stories.viewed, [text('1', 'bob', '').id]);

    await tester.tap(find.byKey(const ValueKey('story_like')));
    await tester.pump();
    expect(stories.likes.single.$2, isTrue);

    await tester.enterText(find.byKey(const ValueKey('story_reply')), 'nice!');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('story_reply_send')));
    await tester.pump();
    expect(chat.replies.single.$1, 'bob');
    expect(chat.replies.single.$3?.snippet, 'Status · first');

    await tester.tap(find.byKey(const ValueKey('story_next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('second'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('story_close')));
    await tester.pumpAndSettle();
  });

  testWidgets('a friend with a story gets a ring on their photo that opens it, and the ring fades once seen', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stories = FakeStories(
      StoryState(
        others: {
          'bob': [text('1', 'bob', 'hello from bob')],
        },
      ),
    );
    var chatOpened = false;
    await tester.pumpWidget(
      wrap(
        Column(
          children: [
            ListTile(
              onTap: () => chatOpened = true,
              leading: const StoryRing(userId: 'bob', child: CircleAvatar()),
              title: const Text('Bob'),
            ),
            const StoryRing(
              userId: 'carol',
              child: CircleAvatar(key: ValueKey('carol')),
            ),
          ],
        ),
        stories,
      ),
    );
    expect(find.byKey(const ValueKey('story_ring_unseen')), findsOneWidget);
    expect(find.byKey(const ValueKey('story_ring_carol')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('story_ring_bob')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('hello from bob'), findsOneWidget);
    expect(chatOpened, isFalse);

    Navigator.of(tester.element(find.text('hello from bob'))).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story_ring_seen')), findsOneWidget);
    await tester.tap(find.text('Bob'));
    expect(chatOpened, isTrue);
  });

  testWidgets('the composer publishes a styled text story', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stories = FakeStories(const StoryState());
    await tester.pumpWidget(wrap(const StoryComposer(), stories));
    final publish = find.byKey(const ValueKey('story_publish'));
    expect(tester.widget<ButtonStyleButton>(publish).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('story_text')), 'Good morning');
    await tester.tap(find.byKey(const ValueKey('story_color')));
    await tester.tap(find.byKey(const ValueKey('story_font')));
    await tester.pump();
    await tester.tap(publish);
    await tester.pump();
    expect(stories.published.single.text, 'Good morning');
    expect(stories.published.single.background, 1);
    expect(stories.published.single.font, 1);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('owners see who viewed and liked their story', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mine = text('9', 'me', 'my day').copyWith(
      audience: const ['bob'],
      viewers: {'bob': StoryView(at: now, liked: true)},
    );
    final stories = FakeStories(StoryState(mine: [mine]));
    await tester.pumpWidget(wrap(const StoryBar(), stories));
    await tester.tap(find.byKey(const ValueKey('story_mine')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 view'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('story_views')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story_viewer_bob')), findsOneWidget);
    expect(stories.viewed, isEmpty);
  });

  test('privacy narrows the audience', () {
    const friends = ['bob', 'carol', 'dave'];
    expect(const StoryPrivacy().select(friends), friends);
    expect(const StoryPrivacy(audience: StoryAudience.only, people: {'carol'}).select(friends), ['carol']);
    expect(const StoryPrivacy(audience: StoryAudience.except, people: {'carol'}).select(friends), ['bob', 'dave']);
  });
}
