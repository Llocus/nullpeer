import '../models/chat_message.dart';
import '../models/message_content.dart';

String? searchSnippet(ChatMessage message, String query) {
  final lower = query.trim().toLowerCase();
  if (lower.isEmpty || message.deleted || message.viewOnce) return null;
  final attachment = message.attachment;
  final content = message.content;
  final candidates = [
    message.text,
    if (attachment != null) attachment.transcript,
    if (attachment != null) attachment.name,
    if (content is PollContent) content.question,
    if (content is LocationContent) content.label,
  ];
  for (final candidate in candidates) {
    if (candidate.toLowerCase().contains(lower)) return candidate;
  }
  return null;
}
