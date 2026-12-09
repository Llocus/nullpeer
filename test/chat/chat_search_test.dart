import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/utils/message_search.dart';
import 'package:nullpeer/features/chat/widgets/chat_area.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../groups/group_widgets_test.dart' as harness show GroupChat, group, groupId, wrap;
import '../groups/group_widgets_test.dart' show preferences;

const total = 3000;

class LongChat extends harness.GroupChat {
  LongChat() : super(harness.group());

  @override
  ChatState build() => ChatState(
    connected: true,
    groups: {harness.groupId: harness.group()},
    conversations: {
      harness.groupId: [
        for (var index = 0; index < total; index++)
          ChatMessage(
            id: 'm$index',
            text: index == 3 ? 'the very first plan for the trip' : (index == total - 1 ? 'latest news' : 'message number $index'),
            sentAt: 1700000000000 + index * 60000,
            senderId: index.isEven ? 'bob' : 'me',
            replyTo: index == total - 2 ? const ReplyReference(messageId: 'm3', senderId: 'bob', snippet: 'the very first plan for the trip') : null,
          ),
      ],
    },
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    preferences = await AppPreferences.load();
    await I18n.instance.setPreference(AppLanguage.english);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness.wrap(const ChatArea(peerId: harness.groupId), LongChat()));
    await tester.pumpAndSettle();
    expect(find.text('latest news'), findsOneWidget);
    expect(find.byKey(const ValueKey('m3')), findsNothing);
  }

  testWidgets('search finds a message thousands of messages back and goes straight to it', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Search in chat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('chat_search')), 'first plan');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat_search_results')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat_search_result_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat_search_results')), findsNothing);
    expect(find.byKey(const ValueKey('m3')), findsOneWidget);
    expect(find.text('latest news'), findsNothing);

    await tester.drag(find.byType(ChatArea), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(find.textContaining('message number'), findsWidgets);
  });

  testWidgets('tapping a reply goes to the original even when it is far back', (tester) async {
    await open(tester);
    await tester.tap(find.text('the very first plan for the trip').first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('m3')), findsOneWidget);
    expect(find.text('latest news'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  test('search looks at text, file names, transcripts, polls and places', () {
    const file = Attachment(
      blobId: 'b',
      key: 'k',
      digest: 'd',
      name: 'Contract.pdf',
      mime: 'application/pdf',
      size: 1,
      kind: AttachmentKind.file,
      transcript: 'call me later',
    );
    expect(searchSnippet(const ChatMessage(id: '1', text: 'Hello there', sentAt: 1, senderId: 'a'), 'hello'), 'Hello there');
    expect(searchSnippet(const ChatMessage(id: '2', text: '', sentAt: 1, senderId: 'a', attachment: file), 'contract'), 'Contract.pdf');
    expect(searchSnippet(const ChatMessage(id: '3', text: '', sentAt: 1, senderId: 'a', attachment: file), 'later'), 'call me later');
    const poll = PollContent(question: 'Pizza tonight?', options: ['yes', 'no'], multiple: false);
    expect(searchSnippet(const ChatMessage(id: '4', text: '', sentAt: 1, senderId: 'a', content: poll), 'pizza'), 'Pizza tonight?');
    const place = LocationContent(latitude: 1, longitude: 2, label: 'Beach house');
    expect(searchSnippet(const ChatMessage(id: '5', text: '', sentAt: 1, senderId: 'a', content: place), 'beach'), 'Beach house');
    expect(searchSnippet(const ChatMessage(id: '6', text: 'hidden', sentAt: 1, senderId: 'a', viewOnce: true), 'hidden'), isNull);
    expect(searchSnippet(const ChatMessage(id: '7', text: 'x', sentAt: 1, senderId: 'a'), '   '), isNull);
  });
}
