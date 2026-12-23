import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/models/photo_grouping.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/chat_area.dart';
import 'package:nullpeer/features/chat/widgets/expressive_messages.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../groups/group_widgets_test.dart' as harness show GroupChat, group, groupId, wrap;
import '../groups/group_widgets_test.dart' show preferences;

Attachment _image(String id) =>
    Attachment(blobId: id.padRight(32, '0'), key: 'k', digest: 'd' * 64, name: '$id.png', mime: 'image/png', size: 100, kind: AttachmentKind.image);

class FixedChat extends harness.GroupChat {
  FixedChat(this.messages) : super(harness.group());

  final List<ChatMessage> messages;

  @override
  ChatState build() => ChatState(connected: true, groups: {harness.groupId: harness.group()}, conversations: {harness.groupId: messages});
}

ChatMessage _saved(String id, int minute, {String sender = 'me'}) =>
    ChatMessage(id: id, text: '', sentAt: 1700000000000 + minute * 1000, senderId: sender, attachment: _image(id), content: const StickerContent());

ChatMessage _photo(String id, DeliveryStatus status) =>
    ChatMessage(id: id, text: '', sentAt: 1700000000000, senderId: 'me', attachment: _image(id), status: status);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  Future<void> open(WidgetTester tester, List<ChatMessage> messages, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness.wrap(const ChatArea(peerId: harness.groupId), FixedChat(messages)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final size in const [Size(1200, 1400), Size(360, 1400)]) {
    for (final sender in const ['me', 'bob']) {
      testWidgets('every saved sticker sent in a row by $sender shows, two per line, at ${size.width}', (tester) async {
        await open(tester, [for (var index = 0; index < 5; index++) _saved('s$index', index, sender: sender)], size);
        final stickers = find.byType(StickerMessage);
        expect(stickers, findsNWidgets(5));
        final boxes = [
          for (var index = 0; index < 5; index++)
            tester.getRect(find.byWidgetPredicate((widget) => widget is StickerMessage && widget.attachment?.blobId.startsWith('s$index') == true)),
        ];
        expect(boxes[0].top, boxes[1].top);
        expect(boxes[0].size, boxes[1].size);
        expect(boxes[0].right, lessThan(boxes[1].left));
        expect(boxes[2].top, greaterThan(boxes[0].bottom));
        expect(boxes[3].top, boxes[2].top);
        expect(boxes[4].top, greaterThan(boxes[2].bottom));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('stickers and GIFs never join a photo grid', () {
    expect(groupConsecutivePhotos([_saved('a', 0), _saved('b', 1)]), isEmpty);
    expect(groupConsecutivePhotos([_photo('a', DeliveryStatus.read), _photo('b', DeliveryStatus.read)]), hasLength(2));
  });

  test('a group is read only when every item was read', () {
    DeliveryStatus of(List<DeliveryStatus> statuses) => groupStatus([for (final status in statuses) _photo('a', status)]);
    expect(of([DeliveryStatus.read, DeliveryStatus.read]), DeliveryStatus.read);
    expect(of([DeliveryStatus.read, DeliveryStatus.delivered]), DeliveryStatus.delivered);
    expect(of([DeliveryStatus.read, DeliveryStatus.sent, DeliveryStatus.delivered]), DeliveryStatus.sent);
    expect(of([DeliveryStatus.read, DeliveryStatus.failed]), DeliveryStatus.failed);
  });

  testWidgets('videos sent together show as covers that open the player', (tester) async {
    ChatMessage video(String id) => ChatMessage(
      id: id,
      text: '',
      sentAt: 1700000000000,
      senderId: 'me',
      attachment: Attachment(
        blobId: id.padRight(32, '0'),
        key: 'k',
        digest: 'd' * 64,
        name: '$id.mp4',
        mime: 'video/mp4',
        size: 100 << 20,
        kind: AttachmentKind.file,
        streamed: true,
      ),
    );
    await open(tester, [video('a'), video('b')], const Size(1200, 900));
    expect(find.byIcon(Icons.play_circle_fill_rounded), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.play_circle_fill_rounded).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('photos sent together show the ticks', (tester) async {
    for (final (last, icon, label) in [(DeliveryStatus.read, Icons.done_all, 'Read'), (DeliveryStatus.delivered, Icons.done_all, 'Delivered')]) {
      await open(tester, [_photo('a', DeliveryStatus.read), _photo('b', last)], const Size(1200, 900));
      expect(find.byIcon(icon), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(label)), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
