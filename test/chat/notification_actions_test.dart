import 'dart:async';

import 'package:nullpeer/core/notifications/system_notifier.dart';
import 'package:nullpeer/features/chat/services/message_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeNotifier implements AlertNotifier {
  final cancelled = <String>[];

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Stream<NotificationResponseAction> get actions => const Stream.empty();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> show(String key, {required String title, required String body, required bool sound, List<NotificationActionOption>? actions}) async {}

  @override
  Future<void> cancel(String key) async => cancelled.add(key);
}

void main() {
  late FakeNotifier notifier;
  late List<(String, String)> replies;
  late List<String> read;
  late List<String> opened;

  setUp(() {
    notifier = FakeNotifier();
    replies = [];
    read = [];
    opened = [];
  });

  Future<void> handle(String actionId, String key, {String? input}) => MessageAlerts.handle(
    NotificationResponseAction(actionId: actionId, payload: key, input: input),
    notifier: notifier,
    reply: (peerId, text) async => replies.add((peerId, text)),
    markRead: read.add,
    open: opened.add,
  );

  test('a conversation notification offers reply and mark as read', () {
    final actions = MessageAlerts.actionsFor('alice')!;
    expect(actions.map((action) => action.id), [MessageAlerts.replyAction, MessageAlerts.markReadAction]);
    expect(actions.first.hasInput, isTrue);
  });

  test('the shared hidden notification has no actions', () {
    expect(MessageAlerts.actionsFor(MessageAlerts.sharedKey), isNull);
  });

  test('reply sends the trimmed text, marks the chat read and clears the alert', () async {
    await handle(MessageAlerts.replyAction, 'alice', input: '  on my way  ');
    expect(replies, [('alice', 'on my way')]);
    expect(read, ['alice']);
    expect(notifier.cancelled, ['alice', MessageAlerts.sharedKey]);
  });

  test('an empty reply opens the conversation instead of sending', () async {
    await handle(MessageAlerts.replyAction, 'alice', input: '   ');
    expect(replies, isEmpty);
    expect(opened, ['alice']);
  });

  test('mark as read only marks and clears', () async {
    await handle(MessageAlerts.markReadAction, 'group:1');
    expect(read, ['group:1']);
    expect(replies, isEmpty);
    expect(notifier.cancelled, ['group:1', MessageAlerts.sharedKey]);
  });

  test('actions on the shared key or unknown ids do nothing', () async {
    await handle(MessageAlerts.replyAction, MessageAlerts.sharedKey, input: 'hi');
    await handle('something_else', 'alice');
    expect(replies, isEmpty);
    expect(read, isEmpty);
    expect(notifier.cancelled, isEmpty);
  });
}
