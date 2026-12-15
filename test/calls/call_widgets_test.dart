import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/core/theme.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/calls/models/call.dart';
import 'package:nullpeer/features/calls/models/group_call.dart';
import 'package:nullpeer/features/calls/providers/call_providers.dart';
import 'package:nullpeer/features/calls/providers/group_call_providers.dart';
import 'package:nullpeer/features/calls/widgets/active_call.dart';
import 'package:nullpeer/features/calls/widgets/call_history.dart';
import 'package:nullpeer/features/calls/widgets/group_call.dart';
import 'package:nullpeer/features/calls/widgets/incoming_call.dart';
import 'package:nullpeer/features/calls/services/peer_volumes.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_area.dart';
import 'package:nullpeer/features/profile/profile_providers.dart';
import 'package:nullpeer/features/saved_notes/saved_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, FakeChat, FakeFriends, FakeNotes, FakeProfile, session;

class HistoryChat extends FakeChat {
  HistoryChat(this.records);

  final List<CallRecord> records;
  final deleted = <int>[];
  var seen = 0;

  @override
  ChatState build() => ChatState(connected: true, calls: records, missedCalls: records.where((record) => record.missed).length);

  @override
  void markCallsSeen() => seen++;

  @override
  void deleteCall(int index) => deleted.add(index);
}

class FakeCalls extends CallController {
  FakeCalls([this.initial]);

  final Call? initial;
  final peerVolumes = PeerVolumes();

  @override
  PeerVolumes? get volumes => peerVolumes;
  final started = <(String, CallKind)>[];
  var hungUp = 0;

  @override
  Call? build() => initial;

  @override
  Future<bool> start(String peerId, CallKind kind) async {
    started.add((peerId, kind));
    state = Call(id: 'a' * 24, peerId: peerId, kind: kind, outgoing: true, phase: CallPhase.outgoing);
    return true;
  }

  @override
  Future<void> hangUp() async {
    hungUp++;
    state = null;
  }
}

late AppPreferences preferences;

Widget wrap(Widget child, {FakeChat? chat, FakeCalls? calls}) => ProviderScope(
  overrides: [
    appPreferencesProvider.overrideWithValue(preferences),
    ownProfileProvider.overrideWith(FakeProfile.new),
    authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
    chatControllerProvider.overrideWith(() => chat ?? FakeChat()),
    friendsProvider.overrideWith(FakeFriends.new),
    savedNotesProvider.overrideWith(FakeNotes.new),
    callControllerProvider.overrideWith(() => calls ?? FakeCalls()),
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

  testWidgets('the incoming call screen answers, declines and minimizes', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: IncomingCallScreen(
          name: 'Bob',
          italic: true,
          kind: CallKind.video,
          onAccept: () => taps.add('accept'),
          onDecline: () => taps.add('decline'),
          onMinimize: () => taps.add('minimize'),
        ),
      ),
    );
    expect(find.text('Video call received'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Bob')).style?.fontStyle, FontStyle.italic);
    expect(find.descendant(of: find.byKey(const ValueKey('incoming_call_accept')), matching: find.byIcon(Icons.videocam_rounded)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('incoming_call_accept')));
    await tester.tap(find.byKey(const ValueKey('incoming_call_decline')));
    await tester.tap(find.byKey(const ValueKey('incoming_call_minimize')));
    expect(taps, ['accept', 'decline', 'minimize']);
  });

  testWidgets('the call history shows records, marks them seen and calls back', (tester) async {
    final chat = HistoryChat([
      CallRecord(peerId: 'bob', outgoing: false, kind: CallKind.voice, result: CallResult.missed, at: DateTime.now().millisecondsSinceEpoch, count: 2),
      CallRecord(peerId: 'bob', outgoing: true, kind: CallKind.video, result: CallResult.answered, at: DateTime.now().millisecondsSinceEpoch, seconds: 75),
    ]);
    final calls = <(String, CallKind)>[];
    await tester.pumpWidget(wrap(CallHistoryView(onCall: (peer, kind) => calls.add((peer, kind))), chat: chat));
    await tester.pumpAndSettle();
    expect(chat.seen, 1);
    expect(find.text('Missed (2)'), findsOneWidget);
    expect(find.text('Outgoing · 01:15'), findsOneWidget);
    final missedName = tester.widgetList<Text>(find.text('bob#12345')).first;
    expect(missedName.style?.color, AppColors.neonRed);
    await tester.tap(find.byKey(const ValueKey('call_history_call_1')));
    await tester.tap(find.byKey(const ValueKey('call_history_0')));
    expect(calls, [('bob', CallKind.video), ('bob', CallKind.voice)]);
    await tester.drag(find.byKey(const ValueKey('call_history_1')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(chat.deleted, [1]);
  });

  testWidgets('the call history explains when it is empty', (tester) async {
    await tester.pumpWidget(wrap(CallHistoryView(onCall: (_, _) {}), chat: HistoryChat(const [])));
    await tester.pumpAndSettle();
    expect(find.text('No calls yet'), findsOneWidget);
  });

  testWidgets('the chat header starts calls and shows a cancellable calling state', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = FakeCalls();
    await tester.pumpWidget(wrap(const ChatArea(peerId: 'bob'), calls: calls));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat_call_voice')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls.started, [('bob', CallKind.voice)]);
    expect(find.text('Calling...'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_call_voice')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat_call_cancel')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls.hungUp, 1);
    expect(find.byKey(const ValueKey('chat_call_video')), findsOneWidget);
  });

  testWidgets('a narrow chat offers voice and video calls from a menu', (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = FakeCalls();
    await tester.pumpWidget(wrap(const ChatArea(peerId: 'bob'), calls: calls));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat_call_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video call'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls.started, [('bob', CallKind.video)]);
  });

  testWidgets('ActiveCallView switches between spotlight and grid, and toggles fullscreen', (tester) async {
    final activeCall = Call(
      id: 'call_123',
      peerId: 'bob',
      kind: CallKind.video,
      outgoing: false,
      phase: CallPhase.active,
      startedAt: DateTime.now().millisecondsSinceEpoch - 5000,
    );
    final calls = FakeCalls(activeCall);
    await tester.pumpWidget(wrap(const ActiveCallView(), calls: calls));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('active_call')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_layout_toggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('call_fullscreen_toggle')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('call_layout_toggle')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('call_local_grid')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('call_fullscreen_toggle')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('call_exit_fullscreen')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('call_exit_fullscreen')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('call_exit_fullscreen')), findsNothing);
  });

  testWidgets('the friend tile opens voice and stream volume up to 200%', (tester) async {
    final calls = FakeCalls(
      Call(
        id: 'b' * 24,
        peerId: 'bob',
        kind: CallKind.video,
        outgoing: true,
        phase: CallPhase.active,
        startedAt: DateTime.now().millisecondsSinceEpoch,
        remoteScreenSharing: true,
      ),
    );
    await tester.pumpWidget(wrap(const ActiveCallView(), calls: calls));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey('call_tile_volume')).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('peer_volume_dialog')), findsOneWidget);
    expect(find.text('Voice volume'), findsOneWidget);
    expect(find.text('Stream volume'), findsOneWidget);
    expect(find.text('100%'), findsNWidgets(2));

    final voice = find.descendant(of: find.byKey(const ValueKey('peer_voice_volume')), matching: find.byType(Slider));
    await tester.drag(voice, const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(calls.peerVolumes.voice('bob'), 2.0);
    expect(find.text('200%'), findsOneWidget);

    final stream = find.descendant(of: find.byKey(const ValueKey('peer_stream_volume')), matching: find.byType(Slider));
    await tester.drag(stream, const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(calls.peerVolumes.stream('bob'), 0.0);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('GroupCallView cycles layouts and toggles fullscreen', (tester) async {
    final groupCall = GroupCall(
      id: 'group_123',
      groupId: 'grp_abc',
      kind: CallKind.video,
      inviter: 'user_1',
      joined: true,
      startedAt: DateTime.now().millisecondsSinceEpoch - 3000,
      participants: {'user_1|dev_1': const GroupParticipant(userId: 'user_1', deviceId: 'dev_1', connected: true)},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(preferences),
          ownProfileProvider.overrideWith(FakeProfile.new),
          authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
          chatControllerProvider.overrideWith(FakeChat.new),
          friendsProvider.overrideWith(FakeFriends.new),
          savedNotesProvider.overrideWith(FakeNotes.new),
          groupCallControllerProvider.overrideWith(() => FakeGroupCalls(groupCall)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: GroupCallView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('group_call_view')), findsOneWidget);
    expect(find.byKey(const ValueKey('group_call_layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('group_call_fullscreen')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('group_call_layout')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('group_call_layout')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('group_call_fullscreen')));
    await tester.pumpAndSettle();
  });
}

class FakeGroupCalls extends GroupCallController {
  FakeGroupCalls([this.initial]);
  final GroupCall? initial;
  @override
  GroupCall? build() => initial;
}
