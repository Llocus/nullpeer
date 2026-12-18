import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_area.dart';
import 'package:nullpeer/features/chat/widgets/media_player_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../groups/group_widgets_test.dart' as harness show GroupChat, group, groupId, wrap;
import '../groups/group_widgets_test.dart' show preferences;

final _video = Attachment(
  blobId: 'clip'.padRight(32, '0'),
  key: 'k',
  digest: 'd' * 64,
  name: 'clip.mp4',
  mime: 'video/mp4',
  size: 4096,
  kind: AttachmentKind.file,
);

List<ChatMessage> _messages(int extra) => [
  for (var index = 0; index < 5; index++) ChatMessage(id: 'm$index', text: 'message $index', sentAt: 1700000000000 + index * 60000, senderId: 'bob'),
  ChatMessage(id: 'video', text: '', sentAt: 1700000400000, senderId: 'bob', attachment: _video),
  for (var index = 0; index < extra; index++) ChatMessage(id: 'new$index', text: 'new $index', sentAt: 1700000500000 + index * 60000, senderId: 'bob'),
];

class GrowingChat extends harness.GroupChat {
  GrowingChat() : super(harness.group());

  @override
  ChatState build() => _state(0);

  ChatState _state(int extra) => ChatState(connected: true, groups: {harness.groupId: harness.group()}, conversations: {harness.groupId: _messages(extra)});

  void receive(int extra) => state = _state(extra);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  testWidgets('a video in the chat keeps its player when new messages arrive', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chat = GrowingChat();
    await tester.pumpWidget(harness.wrap(const ChatArea(peerId: harness.groupId), chat));
    await tester.pumpAndSettle();
    final player = tester.state(find.byType(MediaPlayerCard));

    chat.receive(1);
    await tester.pumpAndSettle();
    expect(find.text('new 0'), findsOneWidget);
    expect(tester.state(find.byType(MediaPlayerCard)), same(player));

    chat.receive(3);
    await tester.pumpAndSettle();
    expect(find.text('new 2'), findsOneWidget);
    expect(tester.state(find.byType(MediaPlayerCard)), same(player));
    expect(player.mounted, isTrue);
  });
}
