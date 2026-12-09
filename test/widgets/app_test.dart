import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/settings/screens/settings_screen.dart' show SettingsTab;
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/session/session_store.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/auth/screens/login_screen.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/friend.dart';
import 'package:nullpeer/features/chat/models/presence.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/auth/services/auth_service.dart';
import 'package:nullpeer/features/home/home_screen.dart';
import 'package:nullpeer/features/profile/profile.dart';
import 'package:nullpeer/features/profile/profile_providers.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:nullpeer/features/servers/models/server.dart';
import 'package:nullpeer/features/servers/providers/servers_providers.dart';
import 'package:nullpeer/features/update/update_controller.dart';
import 'package:nullpeer/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const session = Session(
  token: 't',
  userId: 'me',
  loginId: 'ABCD-EFGH-JKLM',
  handle: 'ghost#00001',
  displayName: '',
  masterPrivateKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
);

class FakeAuth extends AuthController {
  FakeAuth(this.initial);

  final AuthState initial;
  final logins = <(String, String)>[];

  @override
  AuthState build() => initial;

  @override
  Future<bool> login(String identifier, String password, {String? totp}) async {
    logins.add((identifier, password));
    state = const AuthState(status: AuthStatus.signedOut, error: 'ERR_INVALID_CREDENTIALS');
    return false;
  }

  @override
  Future<void> logout() async => state = const AuthState(status: AuthStatus.signedOut);

  @override
  Future<RegisterResult?> register(String username, String password, {String? email, String? otp}) async =>
      const RegisterResult(session: session, recoveryCode: 'AAAA-BBBB-CCCC-DDDD-EEEE-FFFF');
}

class FakeFriends extends FriendsController {
  @override
  FriendsState build() => const FriendsState(
    friends: [
      Friend(id: 'bob', handle: 'bob#12345', accepted: true),
      Friend(id: 'carol', handle: 'carol#22222', incoming: true, note: 'hello from carol'),
    ],
  );

  final accepted = <String>[];

  @override
  Future<String?> accept(String userId) async {
    accepted.add(userId);
    return null;
  }
}

class FakeChat extends ChatController {
  final sent = <(String, String)>[];

  @override
  ChatState build() => ChatState(
    connected: true,
    presence: const {'bob': PresenceStatus.online},
    unread: const {'bob': 2},
    conversations: {
      'bob': [const ChatMessage(id: '1', text: 'hey there', sentAt: 1700000000000, senderId: 'bob')],
    },
  );

  @override
  Future<void> send(String peerId, String text, {Attachment? attachment, ReplyReference? replyTo, bool viewOnce = false}) async => sent.add((peerId, text));

  @override
  void openConversation(String? peerId) {}

  @override
  Future<String?> openRequestNote(String senderId, String sealed) async => senderId == 'carol' ? sealed : null;
}

class FakeProfile extends OwnProfileController {
  @override
  Profile build() => const Profile(displayName: 'Ghost', note: 'testing');
}

class FakeServers extends ServersController {
  @override
  ServersState build() => const ServersState(
    servers: [Server(id: 's1', name: 'Guild', description: 'Our place', owner: true, public: false)],
  );
}

class FakeUpdates extends UpdateController {
  @override
  UpdateState build() => const UpdateState(phase: UpdatePhase.upToDate);

  @override
  void start() {}
}

class FakeNotes extends SavedNotesController {
  @override
  SavedNotesState build() => const SavedNotesState();
}

late AppPreferences preferences;

Widget app(FakeAuth auth, {FakeChat? chat, FakeFriends? friends}) => ProviderScope(
  overrides: [
    appPreferencesProvider.overrideWithValue(preferences),
    ownProfileProvider.overrideWith(FakeProfile.new),
    authControllerProvider.overrideWith(() => auth),
    chatControllerProvider.overrideWith(() => chat ?? FakeChat()),
    friendsProvider.overrideWith(() => friends ?? FakeFriends()),
    serversControllerProvider.overrideWith(FakeServers.new),
    updateControllerProvider.overrideWith(FakeUpdates.new),
    savedNotesProvider.overrideWith(FakeNotes.new),
  ],
  child: const App(),
);

Future<void> setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    for (final family in const ['Roboto', 'sans-serif', 'system-ui']) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  testWidgets('signed out users see the login screen and errors are translated', (tester) async {
    await setSize(tester, const Size(1280, 900));
    final auth = FakeAuth(const AuthState(status: AuthStatus.signedOut));
    await tester.pumpWidget(app(auth));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('login_submit')));
    await tester.pump();
    expect(auth.logins, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('login_identifier')), 'ABCD-EFGH-JKLM');
    await tester.enterText(find.byKey(const ValueKey('login_password')), 'secret password');
    await tester.tap(find.byKey(const ValueKey('login_submit')));
    await tester.pumpAndSettle();
    expect(auth.logins.single, ('ABCD-EFGH-JKLM', 'secret password'));
    expect(find.text('Invalid ID or access key'), findsOneWidget);
  });

  testWidgets('login screen follows the chosen language', (tester) async {
    await setSize(tester, const Size(1280, 900));
    await I18n.instance.setPreference(AppLanguage.portuguese);
    await tester.pumpWidget(app(FakeAuth(const AuthState(status: AuthStatus.signedOut))));
    await tester.pumpAndSettle();
    expect(find.text('Acesso à sua conta'), findsOneWidget);
    await I18n.instance.setPreference(AppLanguage.spanish);
    await tester.pumpAndSettle();
    expect(find.text('Acceso a tu cuenta'), findsOneWidget);
  });

  testWidgets('register and recovery screens open from the login screen', (tester) async {
    await setSize(tester, const Size(1280, 900));
    await tester.pumpWidget(app(FakeAuth(const AuthState(status: AuthStatus.signedOut))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('login_forgot')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recovery_identifier')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recovery_tab_email')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recovery_request_otp')), findsOneWidget);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('login_register')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth_handle')), findsOneWidget);
  });

  testWidgets('creating an account and confirming the recovery code opens the home screen', (tester) async {
    await setSize(tester, const Size(1280, 900));
    await tester.pumpWidget(app(FakeAuth(const AuthState(status: AuthStatus.signedOut))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('login_register')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('auth_handle')), 'ghost');
    await tester.enterText(find.byKey(const ValueKey('auth_password')), 'a long secret password');
    await tester.tap(find.text('GENERATE KEYS'));
    await tester.pumpAndSettle();
    expect(find.text('AAAA-BBBB-CCCC-DDDD-EEEE-FFFF'), findsOneWidget);
    await tester.tap(find.text('CONFIRM'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('auth_handle')), findsNothing);
  });

  testWidgets('desktop home shows conversations, friends and opens a chat', (tester) async {
    await setSize(tester, const Size(1400, 900));
    final chat = FakeChat();
    final friends = FakeFriends();
    await tester.pumpWidget(
      app(
        FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session)),
        chat: chat,
        friends: friends,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('hey there'), findsNothing);
    expect(find.text('Ghost'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('friends_filter_pending')));
    await tester.pumpAndSettle();
    expect(find.text('Reason: hello from carol'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('friend_accept_carol')));
    await tester.pumpAndSettle();
    expect(friends.accepted, ['carol']);
    await tester.tap(find.byKey(const ValueKey('dm_bob')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat_record')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('chat_input')), 'hello bob');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send')));
    await tester.pump();
    expect(chat.sent.single, ('bob', 'hello bob'));
    await tester.tap(find.byKey(const ValueKey('nav_settings')));
    await tester.pumpAndSettle();
    expect(find.text('MY PROFILE'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_nav_chats')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings_send_with_enter')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_nav_audio')));
    await tester.pumpAndSettle();
    expect(find.text('VOICE & VIDEO'), findsOneWidget);
    expect(find.text('Microphone noise removal'), findsOneWidget);
  });

  testWidgets('mobile home navigates between tabs', (tester) async {
    await setSize(tester, const Size(400, 860));
    await tester.pumpWidget(app(FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dm_bob')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mobile_servers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail_s1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('server_connecting')), findsOneWidget);
    expect(find.text('Guild'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('mobile_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab_friends')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile_add_friend')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add_friend_handle')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings_pill_privacy')), findsOneWidget);
  });

  for (final language in [AppLanguage.portuguese, AppLanguage.spanish]) {
    testWidgets('mobile screens fit a narrow phone with large text in ${language.name}', (tester) async {
      await setSize(tester, const Size(340, 720));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await I18n.instance.setPreference(language);
      addTearDown(() => I18n.instance.setPreference(AppLanguage.auto));
      await tester.pumpWidget(app(FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))));
      await tester.pumpAndSettle();

      Future<void> visit(String key) async {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      Future<void> dismiss() async {
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }

      await visit('mobile_profile');
      expect(find.byKey(const ValueKey('status_invisible')), findsOneWidget);
      await dismiss();
      await visit('new_chat');
      await dismiss();
      for (final tab in ['tab_calls', 'tab_friends', 'tab_menu', 'tab_chats']) {
        await visit(tab);
      }
      await visit('tab_friends');
      await visit('mobile_add_friend');
      await dismiss();
      await visit('tab_chats');
      await visit('dm_bob');
      await tester.tap(find.widgetWithIcon(IconButton, Icons.add_circle).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('attach_poll')), findsOneWidget);
      await dismiss();
      await visit('chat_back');
      await visit('mobile_servers');
      await tester.tap(find.byKey(const ValueKey('rail_s1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await visit('mobile_back');
      await visit('tab_menu');
      await visit('menu_settings');
      for (final tab in SettingsTab.values) {
        await tester.ensureVisible(find.byKey(ValueKey('settings_pill_${tab.name}')));
        await visit('settings_pill_${tab.name}');
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
        await tester.pumpAndSettle();
      }
    });
  }
}
