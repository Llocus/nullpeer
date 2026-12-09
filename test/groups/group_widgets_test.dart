import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/calls/providers/call_providers.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_area.dart';
import 'package:nullpeer/features/groups/models/group_state.dart';
import 'package:nullpeer/features/groups/widgets/create_group_sheet.dart';
import 'package:nullpeer/features/groups/widgets/group_info_dialog.dart';
import 'package:nullpeer/features/home/home_section.dart';
import 'package:nullpeer/features/home/widgets/dms_sidebar.dart';
import 'package:nullpeer/features/profile/profile.dart';
import 'package:nullpeer/features/profile/profile_providers.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../calls/call_widgets_test.dart' show FakeCalls;
import '../widgets/app_test.dart' show FakeAuth, FakeChat, FakeFriends, FakeNotes, FakeProfile, session;

const groupId = 'grp_0123456789abcdef01234567';

GroupState group({bool onlyAdminsSend = false, List<String> admins = const ['me']}) =>
    GroupState(id: groupId, name: 'Trip', creator: 'me', members: const ['me', 'bob', 'dave'], admins: admins, version: 1, onlyAdminsSend: onlyAdminsSend);

class GroupChat extends FakeChat {
  GroupChat(this.initial);

  final GroupState initial;
  final created = <(String, Set<String>)>[];
  final updates = <GroupState>[];

  @override
  ChatState build() => ChatState(
    connected: true,
    groups: {groupId: initial},
    profiles: const {'dave': Profile(displayName: 'Dave')},
    unread: const {groupId: 1},
    conversations: {
      groupId: [
        const ChatMessage(id: '1', text: 'hi all', sentAt: 1700000000000, senderId: 'bob'),
        const ChatMessage(id: '2', text: 'hello', sentAt: 1700000001000, senderId: 'dave'),
      ],
    },
  );

  @override
  Future<GroupState?> createGroup(String name, Iterable<String> members, {String photo = ''}) async {
    created.add((name, members.toSet()));
    return GroupState(id: groupId, name: name, creator: 'me', members: {'me', ...members}, admins: const ['me'], version: 1);
  }

  @override
  Future<GroupState?> updateGroup(String groupId, GroupState Function(GroupState current) change, {Iterable<String> notify = const []}) async {
    final next = change(state.groups[groupId]!);
    updates.add(next);
    state = ChatState(connected: true, groups: {groupId: next});
    return next;
  }
}

late AppPreferences preferences;

Widget wrap(Widget child, GroupChat chat) => ProviderScope(
  overrides: [
    appPreferencesProvider.overrideWithValue(preferences),
    ownProfileProvider.overrideWith(FakeProfile.new),
    authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
    chatControllerProvider.overrideWith(() => chat),
    friendsProvider.overrideWith(FakeFriends.new),
    savedNotesProvider.overrideWith(FakeNotes.new),
    callControllerProvider.overrideWith(FakeCalls.new),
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

  testWidgets('the sidebar lists groups with their member count', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      wrap(DmsSidebar(section: HomeSection.conversations, selectedChatId: null, onOpenChat: opened.add, onSection: (_) {}), GroupChat(group())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('3 members'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dm_$groupId')));
    expect(opened, [groupId]);
  });

  testWidgets('a group chat shows who sent each message and lets members write', (tester) async {
    await tester.pumpWidget(wrap(const ChatArea(peerId: groupId), GroupChat(group())));
    await tester.pumpAndSettle();
    expect(find.text('Trip'), findsOneWidget);
    expect(find.byKey(const ValueKey('sender_name_1')), findsOneWidget);
    expect(find.text('Dave'), findsWidgets);
    expect(find.byKey(const ValueKey('group_notice')), findsNothing);
    expect(find.byKey(const ValueKey('chat_call_voice')), findsNothing);
  });

  testWidgets('only admins can write when the group is restricted', (tester) async {
    await tester.pumpWidget(wrap(const ChatArea(peerId: groupId), GroupChat(group(onlyAdminsSend: true, admins: ['bob']))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group_notice')), findsOneWidget);
    expect(find.text('Only admins can send messages.'), findsOneWidget);
  });

  testWidgets('creating a group needs a name and at least one friend', (tester) async {
    final chat = GroupChat(group());
    final opened = <String>[];
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCreateGroupSheet(context, onOpen: opened.add),
            child: const Text('open'),
          ),
        ),
        chat,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final create = find.byKey(const ValueKey('group_create'));
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('group_name')), 'Weekend');
    await tester.tap(find.byKey(const ValueKey('group_pick_bob')));
    await tester.pump();
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(chat.created.single.$1, 'Weekend');
    expect(chat.created.single.$2, {'bob'});
    expect(opened, [groupId]);
  });

  testWidgets('admins manage the group from its info dialog', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = GroupChat(group());
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(onPressed: () => showGroupInfoDialog(context, groupId), child: const Text('open')),
        ),
        chat,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('3 participants'), findsOneWidget);
    expect(find.text('Not in your friends'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group_only_admins')));
    await tester.pumpAndSettle();
    expect(chat.updates.single.onlyAdminsSend, isTrue);
    expect(chat.updates.single.version, 2);

    await tester.tap(find.byKey(const ValueKey('group_member_menu_dave')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make admin'));
    await tester.pumpAndSettle();
    expect(chat.updates.last.admins, ['dave', 'me']);
  });
}
