import 'package:flutter/foundation.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/notifications/system_notifier.dart';
import '../../../core/preferences/app_preferences.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../models/contact_settings.dart';
import '../models/message_content.dart';
import '../models/presence.dart';

class AlertSettings {
  const AlertSettings({
    this.notifications = true,
    this.sound = true,
    this.quietWhenBusy = true,
    this.detail = NotificationDetail.full,
    this.calm = false,
    this.presence = PresenceStatus.online,
  });

  final bool notifications;
  final bool sound;
  final bool quietWhenBusy;
  final NotificationDetail detail;
  final bool calm;
  final PresenceStatus presence;
}

class AlertDecision {
  const AlertDecision({required this.notify, required this.sound});

  final bool notify;
  final bool sound;

  static const none = AlertDecision(notify: false, sound: false);
}

class NotificationText {
  const NotificationText({required this.key, required this.title, required this.body});

  final String key;
  final String title;
  final String body;
}

abstract final class MessageAlerts {
  static const sharedKey = 'nullpeer';

  static bool get soundInApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  static AlertDecision decide(AlertSettings settings, {required Mute? mute, required bool viewing}) {
    if (viewing || (mute?.messages ?? false)) return AlertDecision.none;
    if (settings.quietWhenBusy && settings.presence == PresenceStatus.busy) return AlertDecision.none;
    return AlertDecision(notify: settings.notifications, sound: settings.sound && !settings.calm);
  }

  static NotificationText text(NotificationDetail detail, {required String peerId, required String sender, required ChatMessage message, String? group}) =>
      switch (detail) {
        NotificationDetail.hidden => NotificationText(
          key: sharedKey,
          title: 'NullPeer',
          body: tx(en: 'You received messages', pt: 'Você recebeu mensagens', es: 'Recibiste mensajes'),
        ),
        NotificationDetail.sender => NotificationText(
          key: peerId,
          title: group ?? sender,
          body: group == null
              ? tx(en: 'New private message', pt: 'Nova mensagem privada', es: 'Nuevo mensaje privado')
              : tx(en: 'New message from $sender', pt: 'Nova mensagem de $sender', es: 'Nuevo mensaje de $sender'),
        ),
        NotificationDetail.full => NotificationText(
          key: peerId,
          title: group ?? sender,
          body: group == null ? summary(message) : '$sender: ${summary(message)}',
        ),
      };

  static String summary(ChatMessage message) {
    if (message.viewOnce) return '👁 ${tx(en: 'One-time view', pt: 'Visualização única', es: 'Visualización única')}';
    final text = message.text.trim();
    final label = switch (message.content) {
      PollContent(:final question) => '📊 $question',
      ContactContent(:final name) => '👤 $name',
      LocationContent() => '📍 ${tx(en: 'Location', pt: 'Localização', es: 'Ubicación')}',
      StickerContent() => '🏷️ ${tx(en: 'Sticker', pt: 'Figurinha', es: 'Sticker')}',
      GifContent() => 'GIF',
      final ActivityContent activity => activity.preview,
      final ServerInviteContent invite => invite.preview,
      null => switch (message.attachment?.kind) {
        AttachmentKind.image => '📷 ${tx(en: 'Photo', pt: 'Foto', es: 'Foto')}',
        AttachmentKind.audio => '🎤 ${tx(en: 'Voice message', pt: 'Mensagem de voz', es: 'Mensaje de voz')}',
        AttachmentKind.file => '📄 ${message.attachment!.name}',
        null => '',
      },
    };
    if (label.isEmpty) return text.length > 200 ? '${text.substring(0, 200)}…' : text;
    return text.isEmpty ? label : '$label · ${text.length > 160 ? '${text.substring(0, 160)}…' : text}';
  }

  static const replyAction = 'reply_action';
  static const markReadAction = 'mark_read_action';

  static List<NotificationActionOption>? actionsFor(String key) => key == sharedKey
      ? null
      : [
          NotificationActionOption(
            id: replyAction,
            title: tx(en: 'Reply', pt: 'Responder', es: 'Responder'),
            hasInput: true,
            inputLabel: tx(en: 'Write a message...', pt: 'Escreva uma mensagem...', es: 'Escribe un mensaje...'),
          ),
          NotificationActionOption(
            id: markReadAction,
            title: tx(en: 'Mark as read', pt: 'Marcar como lida', es: 'Marcar como leído'),
          ),
        ];

  static Future<void> handle(
    NotificationResponseAction action, {
    required AlertNotifier notifier,
    required Future<void> Function(String peerId, String text) reply,
    required void Function(String peerId) markRead,
    required void Function(String peerId) open,
  }) async {
    final peerId = action.payload;
    if (peerId.isEmpty || peerId == sharedKey) return;
    switch (action.actionId) {
      case markReadAction:
        markRead(peerId);
        await clear(notifier, peerId);
      case replyAction:
        final text = action.input?.trim() ?? '';
        if (text.isEmpty) {
          open(peerId);
          return;
        }
        await reply(peerId, text);
        markRead(peerId);
        await clear(notifier, peerId);
    }
  }

  static Future<void> clear(AlertNotifier notifier, String peerId) async {
    await notifier.cancel(peerId);
    await notifier.cancel(sharedKey);
  }
}
