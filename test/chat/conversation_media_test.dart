import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/conversation_media.dart';
import 'package:nullpeer/features/chat/widgets/friend_profile_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../groups/group_widgets_test.dart' as harness show GroupChat, group, wrap;
import '../groups/group_widgets_test.dart' show preferences;

Attachment file(String name, String mime, AttachmentKind kind) =>
    Attachment(blobId: name.hashCode.toRadixString(16).padLeft(32, '0'), key: 'k', digest: 'd' * 64, name: name, mime: mime, size: 2048, kind: kind);

final messages = [
  const ChatMessage(id: 't1', text: 'hello', sentAt: 1700000000000, senderId: 'bob'),
  const ChatMessage(id: 't2', text: 'hi', sentAt: 1700000001000, senderId: 'me'),
  ChatMessage(id: 'p1', text: '', sentAt: 1700000002000, senderId: 'bob', attachment: file('beach.jpg', 'image/jpeg', AttachmentKind.image)),
  ChatMessage(id: 'v1', text: '', sentAt: 1700000003000, senderId: 'me', attachment: file('trip.mp4', 'video/mp4', AttachmentKind.file)),
  ChatMessage(id: 'a1', text: '', sentAt: 1700000004000, senderId: 'bob', attachment: file('voice.m4a', 'audio/mp4', AttachmentKind.audio)),
  ChatMessage(id: 'f1', text: '', sentAt: 1700000005000, senderId: 'bob', attachment: file('contract.pdf', 'application/pdf', AttachmentKind.file)),
  ChatMessage(
    id: 's1',
    text: '',
    sentAt: 1700000006000,
    senderId: 'bob',
    content: const StickerContent(),
    attachment: file('s.webp', 'image/webp', AttachmentKind.image),
  ),
  const ChatMessage(id: 'd1', text: '', sentAt: 1700000007000, senderId: 'bob', deleted: true),
];

class MediaChat extends harness.GroupChat {
  MediaChat() : super(harness.group());

  @override
  ChatState build() => ChatState(connected: true, conversations: {'bob': messages});
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  test('messages are counted by kind and stickers or deleted ones are not media', () {
    final stats = ConversationStats.of(messages);
    expect((stats.total, stats[MediaCategory.text], stats[MediaCategory.photo], stats[MediaCategory.video]), (7, 2, 1, 1));
    expect((stats[MediaCategory.audio], stats[MediaCategory.file], stats[MediaCategory.other]), (1, 1, 1));
    expect(sharedMedia(messages).map((message) => message.id), ['v1', 'p1']);
    expect(sharedFiles(messages).map((message) => message.id), ['f1', 'a1']);
  });

  testWidgets('the contact profile shows the counters and the shared media, and a video opens in the media viewer', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <String>[];
    await tester.pumpWidget(
      harness.wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showFriendProfile(context, friendId: 'bob', onOpenMessage: opened.add),
            child: const Text('open'),
          ),
        ),
        MediaChat(),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('conversation_stats_total'))).data, '7');
    expect(find.descendant(of: find.byKey(const ValueKey('conversation_stats_photo')), matching: find.text('1')), findsOneWidget);
    expect(find.text('Shared media (4)'), findsOneWidget);
    expect(find.byKey(const ValueKey('shared_media_v1')), findsOneWidget);
    expect(find.byKey(const ValueKey('shared_media_p1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('shared_media_all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('conversation_media')), findsOneWidget);
    expect(find.byKey(const ValueKey('conversation_media_v1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('conversation_files_tab')));
    await tester.pumpAndSettle();
    expect(find.text('contract.pdf'), findsOneWidget);
    expect(find.text('voice.m4a'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('conversation_media_tab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('conversation_media_v1')));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.byKey(const ValueKey('fullscreen_media_scaffold')), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsOneWidget);
  });
}
