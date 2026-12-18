import 'package:flutter/widgets.dart';

import '../models/attachment.dart';
import '../models/chat_message.dart';
import 'conversation_media.dart';

typedef GalleryPhotos = ({List<Attachment> photos, List<List<String>> holders});

class ConversationGallery extends InheritedWidget {
  const ConversationGallery({super.key, required this.messages, required this.holdersOf, required super.child});

  final List<ChatMessage> messages;
  final List<String> Function(ChatMessage message) holdersOf;

  static ConversationGallery? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<ConversationGallery>();

  GalleryPhotos photos() {
    final shown = [
      for (final message in messages)
        if (!message.deleted && !message.viewOnce && (categoryOf(message) == MediaCategory.photo || categoryOf(message) == MediaCategory.video)) message,
    ];
    return (photos: [for (final message in shown) message.attachment!], holders: [for (final message in shown) holdersOf(message)]);
  }

  @override
  bool updateShouldNotify(ConversationGallery oldWidget) => !identical(oldWidget.messages, messages);
}
