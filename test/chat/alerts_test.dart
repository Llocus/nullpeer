import 'dart:convert';

import 'package:nullpeer/core/notifications/system_notifier.dart';
import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/models/contact_settings.dart';
import 'package:nullpeer/features/chat/models/message_content.dart';
import 'package:nullpeer/features/chat/models/presence.dart';
import 'package:nullpeer/features/chat/services/message_alerts.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage message({String text = '', Attachment? attachment, MessageContent? content, bool viewOnce = false}) =>
    ChatMessage(id: 'm', text: text, sentAt: 1, senderId: 'bob', attachment: attachment, content: content, viewOnce: viewOnce);

void main() {
  test('alerts follow the settings, mutes, busy status and the open chat', () {
    const settings = AlertSettings();
    expect(
      MessageAlerts.decide(settings, mute: null, viewing: false),
      isA<AlertDecision>().having((d) => d.notify, 'notify', true).having((d) => d.sound, 'sound', true),
    );
    expect(MessageAlerts.decide(settings, mute: null, viewing: true).notify, isFalse);
    expect(MessageAlerts.decide(settings, mute: const Mute(messages: true, calls: false), viewing: false).sound, isFalse);
    expect(MessageAlerts.decide(settings, mute: const Mute(messages: false, calls: true), viewing: false).notify, isTrue);
    expect(MessageAlerts.decide(const AlertSettings(presence: PresenceStatus.busy), mute: null, viewing: false).notify, isFalse);
    expect(MessageAlerts.decide(const AlertSettings(presence: PresenceStatus.busy, quietWhenBusy: false), mute: null, viewing: false).notify, isTrue);
    final quiet = MessageAlerts.decide(const AlertSettings(notifications: false, calm: true), mute: null, viewing: false);
    expect((quiet.notify, quiet.sound), (false, false));
  });

  test('notification text reveals only what the chosen level allows', () {
    final secret = message(text: 'the code is 4321');
    final full = MessageAlerts.text(NotificationDetail.full, peerId: 'bob', sender: 'Bob', message: secret);
    expect((full.key, full.title, full.body), ('bob', 'Bob', 'the code is 4321'));
    final sender = MessageAlerts.text(NotificationDetail.sender, peerId: 'bob', sender: 'Bob', message: secret);
    expect(sender.title, 'Bob');
    expect(sender.body, isNot(contains('4321')));
    final hidden = MessageAlerts.text(NotificationDetail.hidden, peerId: 'bob', sender: 'Bob', message: secret);
    expect(hidden.key, MessageAlerts.sharedKey);
    expect('${hidden.title} ${hidden.body}', isNot(anyOf(contains('Bob'), contains('4321'))));
  });

  test('summaries describe media without leaking one-time content', () {
    final photo = Attachment(
      blobId: 'a' * 32,
      key: base64Encode(List.filled(32, 1)),
      digest: 'b' * 64,
      name: 'p.jpg',
      mime: 'image/jpeg',
      size: 1,
      kind: AttachmentKind.image,
    );
    expect(MessageAlerts.summary(message(attachment: photo)), contains('📷'));
    expect(MessageAlerts.summary(message(text: 'look', attachment: photo)), endsWith('look'));
    expect(MessageAlerts.summary(message(text: 'secret', viewOnce: true)), isNot(contains('secret')));
    expect(
      MessageAlerts.summary(
        message(
          content: const PollContent(question: 'Lunch?', options: ['a', 'b'], multiple: false),
        ),
      ),
      '📊 Lunch?',
    );
    expect(MessageAlerts.summary(message(text: 'x' * 500)).length, lessThan(210));
  });

  test('notification ids are stable and positive', () {
    expect(SystemNotifier.idFor('bob'), SystemNotifier.idFor('bob'));
    expect(SystemNotifier.idFor('bob'), isNot(SystemNotifier.idFor('carol')));
    expect(SystemNotifier.idFor('x' * 100), greaterThanOrEqualTo(0));
  });
}
