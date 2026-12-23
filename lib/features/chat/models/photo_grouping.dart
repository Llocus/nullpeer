import 'chat_message.dart';
import 'message_content.dart';

const int maxPhotosInClosedGrid = 4;
const Duration photoGroupInterval = Duration(minutes: 10);

const _photoExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
const _videoExtensions = {'mp4', 'm4v', 'mov', 'webm', 'mkv', 'avi', '3gp'};

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1);
}

bool isGroupableVideo(ChatMessage message) {
  final attachment = message.attachment;
  if (attachment == null) return false;
  if (attachment.kind.name == 'file' || attachment.kind.name == 'image') {
    return _videoExtensions.contains(_extension(attachment.name).toLowerCase());
  }
  return attachment.mime.startsWith('video/');
}

bool isGroupablePhoto(ChatMessage message) {
  final attachment = message.attachment;
  if (attachment == null || message.content != null || message.deleted) return false;
  if (message.text.isNotEmpty || message.replyTo != null || message.forwarded || message.viewOnce) return false;
  if (isGroupableVideo(message)) {
    return true;
  }
  if (attachment.kind.name == 'image') return true;
  if (attachment.kind.name == 'file') {
    return _photoExtensions.contains(_extension(attachment.name).toLowerCase());
  }
  return false;
}

DeliveryStatus groupStatus(Iterable<ChatMessage> messages) {
  const order = [DeliveryStatus.failed, DeliveryStatus.pending, DeliveryStatus.sent, DeliveryStatus.delivered, DeliveryStatus.read];
  final statuses = {for (final message in messages) message.status};
  return order.firstWhere(statuses.contains, orElse: () => DeliveryStatus.pending);
}

class PhotoGroup {
  final List<int> indices;
  const PhotoGroup(this.indices);

  int get leader => indices.first;
  int get oldest => indices.last;
  int get total => indices.length;
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

Map<int, PhotoGroup> groupConsecutivePhotos(List<ChatMessage> messages) {
  final result = <int, PhotoGroup>{};
  var current = <int>[];

  void close() {
    if (current.length >= 2) {
      final group = PhotoGroup(List.unmodifiable(current));
      for (final i in current) {
        result[i] = group;
      }
    }
    current = <int>[];
  }

  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    if (!isGroupablePhoto(message)) {
      close();
      continue;
    }
    if (current.isNotEmpty) {
      final previous = messages[current.last];
      final a = previous.date;
      final b = message.date;
      final fits = previous.senderId == message.senderId && _sameDay(a, b) && a.difference(b).abs() <= photoGroupInterval;
      if (!fits) close();
    }
    current.add(i);
  }
  close();
  return result;
}

bool _pairableSticker(ChatMessage message) => message.content is StickerContent && !message.deleted && !message.viewOnce && message.replyTo == null;

Map<int, int> pairConsecutiveStickers(List<ChatMessage> messages) {
  final pairs = <int, int>{};
  var i = 0;
  while (i + 1 < messages.length) {
    final a = messages[i];
    final b = messages[i + 1];
    if (_pairableSticker(a) &&
        _pairableSticker(b) &&
        a.senderId == b.senderId &&
        _sameDay(a.date, b.date) &&
        a.date.difference(b.date).abs() <= photoGroupInterval) {
      pairs[i] = i + 1;
      i += 2;
    } else {
      i += 1;
    }
  }
  return pairs;
}
