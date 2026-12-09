import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/activities/games/activity_rules.dart';
import 'package:nullpeer/features/activities/providers/activity_providers.dart';
import 'package:nullpeer/features/activities/services/activity_service.dart';
import 'package:nullpeer/features/activities/widgets/activity_card.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/profile/profile_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, FakeChat, FakeFriends, FakeProfile, session;

const id = 'act_0123456789abcdef01234567';

class FakeActivities extends ActivityController {
  final joined = <String>[];
  final actions = <Map<String, dynamic>>[];
  final Map<String, ActivitySession> sessions = {};

  @override
  Map<String, ActivitySession> build() => sessions;

  @override
  Future<void> join(ActivityContent content, {required String host, required String conversation}) async {
    joined.add(conversation);
    sessions[content.id] = ActivitySession(
      id: content.id,
      type: ActivityType.ticTacToe,
      host: host,
      conversation: conversation,
      state: initialState(ActivityType.ticTacToe, host)!..['next'] = 'b',
      updatedAt: 0,
    );
    state = {...sessions};
  }

  @override
  Future<bool> act(String id, Map<String, dynamic> action) async {
    actions.add(action);
    return true;
  }
}

late AppPreferences preferences;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  testWidgets('joining from the invite card opens the board and plays on my turn', (tester) async {
    final activities = FakeActivities();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(preferences),
          ownProfileProvider.overrideWith(FakeProfile.new),
          authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
          chatControllerProvider.overrideWith(FakeChat.new),
          friendsProvider.overrideWith(FakeFriends.new),
          activityControllerProvider.overrideWith(() => activities),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: ActivityConversation(
              conversation: 'bob',
              child: ActivityCard(
                content: ActivityContent(id: id, kind: 'ticTacToe'),
                host: 'bob',
                mine: false,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Tic-tac-toe'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity_open_$id')));
    await tester.pumpAndSettle();
    expect(activities.joined, ['bob']);
    expect(find.text('Your turn'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ttt_4')));
    await tester.pump();
    expect(activities.actions.single, {'t': 'play', 'cell': 4});
  });
}
