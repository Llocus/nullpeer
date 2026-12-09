import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';

import '../../../core/crypto/aead.dart';
import '../../../core/crypto/kdf.dart';
import '../../../core/crypto/kdf_platform.dart' as platform;
import '../../../core/i18n/translations.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../models/message_content.dart';

class ConversationExport {
  const ConversationExport({required this.peerId, required this.title, required this.messages});

  final String peerId;
  final String title;
  final List<ChatMessage> messages;
}

enum BackupProblem { notBackup, newerVersion, tooLarge, wrongPassword, malformed, otherAccount }

class BackupException implements Exception {
  const BackupException(this.problem);

  final BackupProblem problem;
}

class BackupContents {
  const BackupContents({required this.conversations, required this.nicknames});

  final Map<String, List<ChatMessage>> conversations;
  final Map<String, String> nicknames;
}

abstract final class HistoryArchive {
  static const maxBackupSize = 200 << 20;
  static const maxConversations = 5000;
  static const maxMessagesPerConversation = 500000;
  static const minPasswordLength = 8;
  static const _magic = [0x41, 0x47, 0x42, 0x4B, 0x32];
  static const _saltLength = 16;
  static const _memory = 47104;
  static const _iterations = 2;

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String stamp(DateTime date) => '${_two(date.day)}/${_two(date.month)}/${date.year} ${_two(date.hour)}:${_two(date.minute)}';

  static String fileDate(DateTime date) => '${date.year}${_two(date.month)}${_two(date.day)}';

  static String safeFileName(String text, {int max = 60}) {
    var name = text.trim().replaceAll(RegExp(r'[^\p{L}\p{N}_\-. ]', unicode: true), '_').replaceAll(RegExp(r'\s+'), '_');
    name = name.replaceAll(RegExp('_+'), '_').replaceAll(RegExp(r'^[._]+|[._]+$'), '');
    if (name.length > max) name = name.substring(0, max);
    return name.isEmpty ? 'chat' : name;
  }

  static String describe(ChatMessage message) {
    if (message.deleted) return tx(en: '[deleted message]', pt: '[mensagem apagada]', es: '[mensaje borrado]');
    if (message.viewOnce) return tx(en: '[one-time view media]', pt: '[mídia de visualização única]', es: '[medio de visualización única]');
    String withCaption(String label) => message.text.trim().isEmpty ? label : '$label ${message.text}';
    String file(String label, Attachment attachment) => '[$label: ${attachment.name} (${_size(attachment.size)})]';
    final attachment = message.attachment;
    return switch (message.content) {
      PollContent(:final question, :final options) => _labeled(tx(en: 'poll', pt: 'enquete', es: 'encuesta'), '$question — ${options.join(' | ')}'),
      ContactContent(:final name) => tx(en: '[contact: $name]', pt: '[contato: $name]', es: '[contacto: $name]'),
      LocationContent(:final label, :final coordinates) => _labeled(
        tx(en: 'location', pt: 'localização', es: 'ubicación'),
        [if (label.isNotEmpty) label, coordinates].join(' • '),
      ),
      StickerContent() => tx(en: '[sticker]', pt: '[figurinha]', es: '[sticker]'),
      GifContent() => '[GIF]',
      ActivityContent(:final kind) => '[${ActivityContent.activityName(kind)}]',
      ServerInviteContent(:final serverName) => '[${tx(en: 'server invite', pt: 'convite para servidor', es: 'invitación a servidor')}: $serverName]',
      null => switch (attachment?.kind) {
        AttachmentKind.image => withCaption(file(tx(en: 'photo', pt: 'foto', es: 'foto'), attachment!)),
        AttachmentKind.audio => withCaption(file(tx(en: 'audio', pt: 'áudio', es: 'audio'), attachment!)),
        AttachmentKind.file => withCaption(file(tx(en: 'file', pt: 'arquivo', es: 'archivo'), attachment!)),
        null => message.text,
      },
    };
  }

  static String _labeled(String label, String detail) => '[$label: $detail]';

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String _reactions(ChatMessage message) {
    final parts = [
      for (final entry in message.reactions.entries)
        if (entry.value.isNotEmpty) entry.value.length > 1 ? '${entry.key}×${entry.value.length}' : entry.key,
    ];
    return parts.isEmpty ? '' : tx(en: ' [reactions: ${parts.join(' ')}]', pt: ' [reações: ${parts.join(' ')}]', es: ' [reacciones: ${parts.join(' ')}]');
  }

  static List<ChatMessage> _sorted(List<ChatMessage> messages) => [...messages]..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  static String toText(
    ConversationExport chat, {
    required String userId,
    required String myName,
    required String Function(String senderId) nameOf,
    required DateTime now,
  }) {
    final count = chat.messages.length;
    final buffer = StringBuffer()
      ..writeln(tx(en: 'Chat: ${chat.title}', pt: 'Conversa: ${chat.title}', es: 'Conversación: ${chat.title}'))
      ..writeln(tx(en: 'Exported from NullPeer on ${stamp(now)}', pt: 'Exportada do NullPeer em ${stamp(now)}', es: 'Exportada de NullPeer el ${stamp(now)}'))
      ..writeln(count == 1 ? tx(en: '1 message', pt: '1 mensagem', es: '1 mensaje') : tx(en: '$count messages', pt: '$count mensagens', es: '$count mensajes'))
      ..writeln(
        tx(
          en: 'WARNING: this file is NOT encrypted; anyone who opens it can read the chat. Keep it somewhere safe.',
          pt: 'ATENÇÃO: este arquivo NÃO é cifrado; quem o abrir lê a conversa. Guarde em lugar seguro.',
          es: 'ATENCIÓN: este archivo NO está cifrado; quien lo abra lee la conversación. Guárdalo en un lugar seguro.',
        ),
      )
      ..writeln('=' * 60)
      ..writeln();
    for (final message in _sorted(chat.messages)) {
      var text = describe(message);
      if (!message.deleted) {
        if (message.edited) text += tx(en: ' (edited)', pt: ' (editada)', es: ' (editado)');
        text += _reactions(message);
      }
      final author = message.senderId == userId ? myName : nameOf(message.senderId);
      final lines = text.split('\n');
      buffer.writeln('[${stamp(message.date)}] $author: ${lines.first}');
      for (final extra in lines.skip(1)) {
        buffer.writeln('    $extra');
      }
    }
    return buffer.toString();
  }

  static Map<String, dynamic> toMap(
    ConversationExport chat, {
    required String userId,
    required String myName,
    required String Function(String senderId) nameOf,
  }) => {
    'chat_id': chat.peerId,
    'title': chat.title,
    'messages': [
      for (final message in _sorted(chat.messages))
        {
          'id': message.id,
          'sent_at': DateTime.fromMillisecondsSinceEpoch(message.sentAt, isUtc: true).toIso8601String(),
          'sender': message.senderId == userId ? myName : nameOf(message.senderId),
          'sender_id': message.senderId,
          'mine': message.senderId == userId,
          'text': message.deleted || message.viewOnce ? '' : message.text,
          'description': describe(message),
          if (message.attachment != null && !message.viewOnce)
            'file': {'name': message.attachment!.name, 'size': message.attachment!.size, 'mime': message.attachment!.mime},
          if (message.reactions.isNotEmpty) 'reactions': message.reactions,
          'edited': message.edited,
          'deleted': message.deleted,
        },
    ],
  };

  static Uint8List conversationFile(
    ConversationExport chat, {
    required bool json,
    required String userId,
    required String myName,
    required String Function(String) nameOf,
    required DateTime now,
  }) {
    if (!json) return Uint8List.fromList(utf8.encode(toText(chat, userId: userId, myName: myName, nameOf: nameOf, now: now)));
    final map = toMap(chat, userId: userId, myName: myName, nameOf: nameOf)..['exported_at'] = now.toUtc().toIso8601String();
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(map)));
  }

  static Uint8List allChatsZip(
    List<ConversationExport> chats, {
    required String userId,
    required String myName,
    required String Function(String) nameOf,
    required DateTime now,
  }) {
    final archive = Archive();
    final used = <String>{};
    final all = <Map<String, dynamic>>[];
    for (final chat in chats) {
      if (chat.messages.isEmpty) continue;
      var name = safeFileName(chat.title);
      for (var suffix = 2; !used.add(name); suffix++) {
        name = '${safeFileName(chat.title)}_$suffix';
      }
      archive.addFile(ArchiveFile.bytes('chats/$name.txt', utf8.encode(toText(chat, userId: userId, myName: myName, nameOf: nameOf, now: now))));
      all.add(toMap(chat, userId: userId, myName: myName, nameOf: nameOf));
    }
    archive
      ..addFile(
        ArchiveFile.bytes(
          'all_chats.json',
          utf8.encode(const JsonEncoder.withIndent('  ').convert({'exported_at': now.toUtc().toIso8601String(), 'chats': all})),
        ),
      )
      ..addFile(
        ArchiveFile.bytes(
          tx(en: 'README.txt', pt: 'LEIA-ME.txt', es: 'LEEME.txt'),
          utf8.encode(
            tx(
              en: 'History exported from NullPeer.\n- chats/: one chat per file, as text.\n- all_chats.json: the same chats as data.\nText and data only: photos, audio and files appear by name, without their content.\nWARNING: these files are NOT encrypted. Keep them somewhere safe and delete them when you no longer need them.\n',
              pt: 'Histórico exportado do NullPeer.\n- chats/: uma conversa por arquivo, em texto.\n- all_chats.json: as mesmas conversas em formato de dados.\nSó texto e dados: fotos, áudios e arquivos aparecem pelo nome, sem o conteúdo.\nATENÇÃO: estes arquivos NÃO são cifrados. Guarde em lugar seguro e apague quando não precisar mais.\n',
              es: 'Historial exportado de NullPeer.\n- chats/: una conversación por archivo, en texto.\n- all_chats.json: las mismas conversaciones como datos.\nSolo texto y datos: fotos, audios y archivos aparecen por el nombre, sin su contenido.\nATENCIÓN: estos archivos NO están cifrados. Guárdalos en un lugar seguro y bórralos cuando ya no los necesites.\n',
            ),
          ),
        ),
      );
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static Future<SecretKey> _key(String password, List<int> salt) async => SecretKey(
    (await platform.argon2Derive(password: utf8.encode(password), salt: salt, memory: _memory, iterations: _iterations, parallelism: 1)).sublist(0, 32),
  );

  static Future<Uint8List> createBackup({
    required String password,
    required String userId,
    required Map<String, List<ChatMessage>> conversations,
    required Map<String, String> nicknames,
    required DateTime now,
  }) async {
    final payload = {
      'format': 'nullpeer-backup',
      'version': 2,
      'account': userId,
      'exported_at': now.toUtc().toIso8601String(),
      'nicknames': nicknames,
      'conversations': {
        for (final entry in conversations.entries)
          if (entry.key != userId)
            entry.key: [
              for (final message in entry.value)
                if (!message.deleted && !message.viewOnce) message.toJson(),
            ],
      },
    };
    final salt = Kdf.randomBytes(_saltLength);
    final compressed = GZipEncoder().encodeBytes(utf8.encode(jsonEncode(payload)));
    final sealed = await Aead.seal(await _key(password, salt), compressed, aad: _magic);
    return Uint8List.fromList([..._magic, ...salt, ...sealed]);
  }

  static Future<BackupContents> openBackup(Uint8List file, {required String password, required String userId}) async {
    if (file.length > maxBackupSize) throw const BackupException(BackupProblem.tooLarge);
    if (file.length < 4 || String.fromCharCodes(file.sublist(0, 3)) != 'AGB') throw const BackupException(BackupProblem.notBackup);
    if (file.length < _magic.length + _saltLength + 28 || String.fromCharCodes(file.sublist(0, 4)) != 'AGBK') {
      throw const BackupException(BackupProblem.notBackup);
    }
    if (file[4] != _magic[4]) throw BackupException(file[4] > _magic[4] ? BackupProblem.newerVersion : BackupProblem.notBackup);
    final salt = file.sublist(_magic.length, _magic.length + _saltLength);
    final List<int> compressed;
    try {
      compressed = await Aead.open(await _key(password, salt), file.sublist(_magic.length + _saltLength), aad: _magic);
    } on SecretBoxAuthenticationError {
      throw const BackupException(BackupProblem.wrongPassword);
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(GZipDecoder().decodeBytes(compressed)));
    } on Exception {
      throw const BackupException(BackupProblem.malformed);
    }
    if (json is! Map || json['format'] != 'nullpeer-backup' || json['version'] != 2 || json['conversations'] is! Map) {
      throw const BackupException(BackupProblem.malformed);
    }
    if (json['account'] != userId) throw const BackupException(BackupProblem.otherAccount);
    final raw = json['conversations'] as Map;
    if (raw.length > maxConversations) throw const BackupException(BackupProblem.malformed);
    final conversations = <String, List<ChatMessage>>{};
    for (final entry in raw.entries) {
      final peerId = entry.key;
      final messages = entry.value;
      if (peerId is! String || peerId.isEmpty || peerId.length > 64 || messages is! List || messages.length > maxMessagesPerConversation) {
        throw const BackupException(BackupProblem.malformed);
      }
      conversations[peerId] = [
        for (final item in messages)
          if (item is Map<String, dynamic>)
            if (ChatMessage.fromJson(item) case final message?
                when message.text.length <= 8000 && (message.attachment == null || message.attachment!.size <= Attachment.maxSize))
              message,
      ];
    }
    final nicknames = json['nicknames'];
    return BackupContents(
      conversations: conversations,
      nicknames: {
        if (nicknames is Map)
          for (final entry in nicknames.entries)
            if (entry.key is String && entry.value is String) entry.key as String: entry.value as String,
      },
    );
  }

  static String backupFileName(DateTime now) => 'nullpeer_backup_${fileDate(now)}.npbackup';

  static String zipFileName(DateTime now) => 'nullpeer_history_${fileDate(now)}.zip';

  static String conversationFileName(String title, DateTime now, {required bool json}) =>
      'nullpeer_${safeFileName(title)}_${fileDate(now)}.${json ? 'json' : 'txt'}';
}
