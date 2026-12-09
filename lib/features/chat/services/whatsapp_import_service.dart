import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/chat_message.dart';
import 'chat_history.dart';

class WhatsAppMessage {
  final DateTime timestamp;
  final String sender;
  final String text;
  final String? attachmentFilename;
  final bool isSystem;

  const WhatsAppMessage({required this.timestamp, required this.sender, required this.text, this.attachmentFilename, this.isSystem = false});
}

class WhatsAppChat {
  final String title;
  final List<String> participants;
  final List<WhatsAppMessage> messages;
  final Map<String, Uint8List> mediaFiles;

  const WhatsAppChat({required this.title, required this.participants, required this.messages, this.mediaFiles = const {}});
}

class WhatsAppImportService {
  static final _iosRegex = RegExp(r'^\[(\d{1,2}[\/.-]\d{1,2}[\/.-]\d{2,4}),\s+(\d{1,2}:\d{2}(?::\d{2})?(?:\s+[AP]M)?)\]\s+(.*?)$', caseSensitive: false);

  static final _androidRegex = RegExp(r'^(\d{1,2}[\/.-]\d{1,2}[\/.-]\d{2,4}),\s+(\d{1,2}:\d{2}(?::\d{2})?(?:\s+[AP]M)?)\s+-\s+(.*?)$', caseSensitive: false);

  static final _attachmentRegex = RegExp(
    r'(?:<attached:\s*([^>]+)>|([^\s:]+\.[a-zA-Z0-9]{3,4})\s+\((?:file attached|arquivo anexado|archivo adjunto)\)|<Media omitted>|<Mídia ocultada>|<Multimedia omitido>)',
    caseSensitive: false,
  );

  static DateTime? parseTimestamp(String dateStr, String timeStr) {
    try {
      final dateParts = dateStr.split(RegExp(r'[\/.-]')).map(int.parse).toList();
      if (dateParts.length != 3) return null;

      int day, month, year;
      if (dateParts[0] > 12) {
        day = dateParts[0];
        month = dateParts[1];
        year = dateParts[2];
      } else if (dateParts[1] > 12) {
        month = dateParts[0];
        day = dateParts[1];
        year = dateParts[2];
      } else {
        day = dateParts[0];
        month = dateParts[1];
        year = dateParts[2];
      }

      if (year < 100) year += 2000;

      final cleanTime = timeStr.trim().toUpperCase();
      final isPm = cleanTime.contains('PM');
      final isAm = cleanTime.contains('AM');
      final withoutAmPm = cleanTime.replaceAll(RegExp(r'\s*[AP]M'), '').trim();

      final timeParts = withoutAmPm.split(':').map(int.parse).toList();
      var hour = timeParts[0];
      final minute = timeParts[1];
      final second = timeParts.length > 2 ? timeParts[2] : 0;

      if (isPm && hour < 12) hour += 12;
      if (isAm && hour == 12) hour = 0;

      return DateTime(year, month, day, hour, minute, second);
    } catch (_) {
      return null;
    }
  }

  static WhatsAppChat parseText(String content, {String defaultTitle = 'WhatsApp Chat'}) {
    final lines = const LineSplitter().convert(content);
    final messages = <WhatsAppMessage>[];
    final participants = <String>{};

    DateTime? currentTimestamp;
    String? currentSender;
    final currentTextLines = <String>[];
    String? currentAttachment;
    var currentIsSystem = false;

    void flushMessage() {
      if (currentTimestamp != null && (currentSender != null || currentIsSystem)) {
        final text = currentTextLines.join('\n').trim();
        messages.add(
          WhatsAppMessage(
            timestamp: currentTimestamp,
            sender: currentSender ?? 'System',
            text: text,
            attachmentFilename: currentAttachment,
            isSystem: currentIsSystem,
          ),
        );
        if (currentSender != null && !currentIsSystem) {
          participants.add(currentSender);
        }
      }
      currentTextLines.clear();
      currentAttachment = null;
      currentIsSystem = false;
    }

    for (final line in lines) {
      final cleanLine = line.replaceAll('\u200e', '').replaceAll('\u200f', '').trimRight();
      if (cleanLine.isEmpty) continue;

      Match? match = _iosRegex.firstMatch(cleanLine);
      match ??= _androidRegex.firstMatch(cleanLine);

      if (match != null) {
        flushMessage();

        final dateStr = match.group(1)!;
        final timeStr = match.group(2)!;
        final remainder = match.group(3)!;

        final ts = parseTimestamp(dateStr, timeStr) ?? DateTime.now();
        currentTimestamp = ts;

        final colonIdx = remainder.indexOf(': ');
        if (colonIdx > 0) {
          currentSender = remainder.substring(0, colonIdx).trim();
          final body = remainder.substring(colonIdx + 2);

          final attachMatch = _attachmentRegex.firstMatch(body);
          if (attachMatch != null) {
            currentAttachment = attachMatch.group(1) ?? attachMatch.group(2);
          }
          currentTextLines.add(body);
          currentIsSystem = false;
        } else {
          currentSender = null;
          currentIsSystem = true;
          currentTextLines.add(remainder);
        }
      } else {
        currentTextLines.add(cleanLine);
      }
    }

    flushMessage();

    return WhatsAppChat(title: defaultTitle, participants: participants.toList()..sort(), messages: messages);
  }

  static WhatsAppChat? parseZip(Uint8List zipBytes, {String defaultTitle = 'WhatsApp Chat'}) {
    try {
      final archive = ZipDecoder().decodeBytes(zipBytes);
      ArchiveFile? chatTxtFile;
      final mediaMap = <String, Uint8List>{};

      for (final file in archive) {
        if (!file.isFile) continue;
        final lower = file.name.toLowerCase();
        if (lower.endsWith('.txt')) {
          chatTxtFile ??= file;
        } else {
          mediaMap[file.name] = file.content;
        }
      }

      if (chatTxtFile == null) return null;

      final text = utf8.decode(chatTxtFile.content as List<int>, allowMalformed: true);
      final parsed = parseText(text, defaultTitle: defaultTitle);

      return WhatsAppChat(title: parsed.title, participants: parsed.participants, messages: parsed.messages, mediaFiles: mediaMap);
    } catch (_) {
      return null;
    }
  }

  static Future<String> importToChatHistory({
    required WhatsAppChat chat,
    required EncryptedChatHistory history,
    required String currentUserId,
    String? mySenderName,
  }) async {
    final conversationId = 'wa_${DateTime.now().millisecondsSinceEpoch}';
    final chatMessages = <ChatMessage>[];

    for (var i = 0; i < chat.messages.length; i++) {
      final m = chat.messages[i];
      final isMine = mySenderName != null && m.sender.toLowerCase() == mySenderName.toLowerCase();
      final senderId = isMine ? currentUserId : 'wa_${m.sender.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_')}';

      chatMessages.add(
        ChatMessage(id: '$conversationId-$i', senderId: senderId, text: m.text, sentAt: m.timestamp.millisecondsSinceEpoch, status: DeliveryStatus.delivered),
      );
    }

    final snapshot = ChatSnapshot(
      conversations: {conversationId: chatMessages},
      pinned: const [],
      archived: {conversationId},
      nicknames: {for (final p in chat.participants) 'wa_${p.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_')}': p},
    );

    await history.save(snapshot);
    return conversationId;
  }
}
