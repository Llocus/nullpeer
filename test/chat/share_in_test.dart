import 'dart:io';

import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/auth/providers/auth_providers.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/providers/friends_providers.dart';
import 'package:nullpeer/features/chat/services/share_in.dart';
import 'package:nullpeer/features/chat/services/share_received.dart';
import 'package:nullpeer/features/chat/widgets/share_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/app_test.dart' show FakeAuth, FakeChat, FakeFriends, session;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
    PendingShare.instance.discard();
  });

  test('shared text is trimmed and only existing files are kept with safe names', () {
    final items = filterShared(
      text: '  look at this  ',
      files: [(path: 'file:///data/a/photo.jpg', name: null), (path: '/missing.png', name: null), (path: '/data/b', name: '../evil/name.pdf')],
      exists: (path) => path != '/missing.png',
    );
    expect(items.first.text, 'look at this');
    expect(items.skip(1).map((item) => (item.path, item.name)), [('/data/a/photo.jpg', 'photo.jpg'), ('/data/b', '.._evil_name.pdf')]);
  });

  test('a share from Android becomes pending items, ignoring malformed entries', () {
    final folder = Directory.systemTemp.createTempSync('share');
    addTearDown(() => folder.deleteSync(recursive: true));
    final shared = File('${folder.path}/clip.mp4')..writeAsBytesSync([1, 2, 3]);
    ShareIn.deliver({
      'text': 'caption',
      'files': [
        {'path': shared.path, 'name': 'clip.mp4'},
        {'name': 'no path'},
        'nonsense',
      ],
    });
    final items = PendingShare.instance.waiting.value;
    expect(items.first.text, 'caption');
    expect(items.where((item) => item.isFile).single.path, shared.path);
    ShareIn.deliver('not a map');
    expect(PendingShare.instance.waiting.value, items);
  });

  test('picked items wait for the chosen conversation only', () {
    PendingShare.instance.receive([const SharedItem.text('hello')]);
    PendingShare.instance.pickChat('bob');
    expect(PendingShare.instance.waiting.value, isEmpty);
    expect(PendingShare.instance.consumeFor('carol'), isEmpty);
    expect(PendingShare.instance.consumeFor('bob').single.text, 'hello');
    expect(PendingShare.instance.consumeFor('bob'), isEmpty);
  });

  testWidgets('the picker lists saved messages first, then friends, and hands over the choice', (tester) async {
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    PendingShare.instance.receive([const SharedItem.text('hello')]);
    String? picked;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(preferences),
          authControllerProvider.overrideWith(() => FakeAuth(const AuthState(status: AuthStatus.signedIn, session: session))),
          chatControllerProvider.overrideWith(FakeChat.new),
          friendsProvider.overrideWith(FakeFriends.new),
        ],
        child: MaterialApp(
          home: Scaffold(body: SharePicker(onPick: (id) => picked = id)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final saved = tester.getTopLeft(find.byKey(const ValueKey('share_pick_me')));
    final friend = tester.getTopLeft(find.byKey(const ValueKey('share_pick_bob')));
    expect(saved.dy, lessThan(friend.dy));
    expect(find.text('hello'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('share_pick_bob')));
    expect(picked, 'bob');
    expect(PendingShare.instance.consumeFor('bob').single.text, 'hello');
  });
}
