import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/widgets/message_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<int> swipe(WidgetTester tester, Offset by, {PointerDeviceKind kind = PointerDeviceKind.touch}) async {
    var replies = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageRow(
            message: const ChatMessage(id: 'm1', text: 'hello there', sentAt: 1, senderId: 'friend'),
            mine: false,
            showDate: false,
            senderName: 'Friend',
            userId: 'me',
            callbacks: MessageCallbacks(onDelete: () {}, onReply: () => replies++),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(tester.getCenter(find.text('hello there')), kind: kind);
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(by / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return replies;
  }

  testWidgets('dragging a message to the right replies to it, by touch or mouse', (tester) async {
    expect(await swipe(tester, const Offset(120, 0)), 1);
    expect(await swipe(tester, const Offset(120, 0), kind: PointerDeviceKind.mouse), 1);
  });

  testWidgets('a short drag or a drag to the left does not reply', (tester) async {
    expect(await swipe(tester, const Offset(30, 0)), 0);
    expect(await swipe(tester, const Offset(-120, 0)), 0);
  });
}
