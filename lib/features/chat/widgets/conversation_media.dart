import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../models/message_content.dart';
import '../providers/chat_providers.dart';
import '../utils/chat_time.dart';
import 'attachments.dart';
import 'fullscreen_media_viewer.dart';

enum MediaCategory { text, photo, video, audio, file, other }

MediaCategory categoryOf(ChatMessage message) {
  final attachment = message.attachment;
  final content = message.content;
  if (content is StickerContent || content is GifContent) return MediaCategory.other;
  if (attachment == null) return content == null && message.text.trim().isNotEmpty ? MediaCategory.text : MediaCategory.other;
  if (attachment.isAudio || attachment.mime.startsWith('audio/')) return MediaCategory.audio;
  if (attachment.mime.startsWith('video/')) return MediaCategory.video;
  if (attachment.kind == AttachmentKind.image) return MediaCategory.photo;
  return MediaCategory.file;
}

class ConversationStats {
  const ConversationStats({this.total = 0, this.counts = const {}});

  final int total;
  final Map<MediaCategory, int> counts;

  int operator [](MediaCategory category) => counts[category] ?? 0;

  static ConversationStats of(List<ChatMessage> messages) {
    final counts = <MediaCategory, int>{};
    var total = 0;
    for (final message in messages) {
      if (message.deleted) continue;
      total++;
      final category = categoryOf(message);
      counts[category] = (counts[category] ?? 0) + 1;
    }
    return ConversationStats(total: total, counts: counts);
  }
}

List<ChatMessage> sharedMedia(List<ChatMessage> messages) => [
  for (final message in messages.reversed)
    if (!message.deleted && !message.viewOnce && (categoryOf(message) == MediaCategory.photo || categoryOf(message) == MediaCategory.video)) message,
];

List<ChatMessage> sharedFiles(List<ChatMessage> messages) => [
  for (final message in messages.reversed)
    if (!message.deleted && !message.viewOnce && (categoryOf(message) == MediaCategory.file || categoryOf(message) == MediaCategory.audio)) message,
];

class ConversationStatsCard extends StatelessWidget {
  const ConversationStatsCard({super.key, required this.stats});

  final ConversationStats stats;

  @override
  Widget build(BuildContext context) {
    final chips = [
      (Icons.chat_bubble_outline_rounded, tx(en: 'Texts', pt: 'Textos', es: 'Textos'), MediaCategory.text),
      (Icons.photo_outlined, tx(en: 'Photos', pt: 'Fotos', es: 'Fotos'), MediaCategory.photo),
      (Icons.videocam_outlined, tx(en: 'Videos', pt: 'Vídeos', es: 'Videos'), MediaCategory.video),
      (Icons.mic_none_rounded, tx(en: 'Audio', pt: 'Áudios', es: 'Audios'), MediaCategory.audio),
      (Icons.insert_drive_file_outlined, tx(en: 'Files', pt: 'Arquivos', es: 'Archivos'), MediaCategory.file),
    ];
    return Container(
      key: const ValueKey('conversation_stats'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.ink(0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_outlined, color: AppColors.neonCyan, size: 18),
              const SizedBox(width: 8),
              Text(
                tx(en: 'Chat statistics', pt: 'Estatísticas da conversa', es: 'Estadísticas del chat'),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.neonCyan.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.neonCyan.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tx(en: 'Total messages', pt: 'Total de mensagens', es: 'Mensajes totales'),
                    style: TextStyle(color: AppColors.ink(0.7), fontSize: 13),
                  ),
                ),
                Text(
                  '${stats.total}',
                  key: const ValueKey('conversation_stats_total'),
                  style: TextStyle(color: AppColors.neonCyan, fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (icon, label, category) in chips)
                Container(
                  key: ValueKey('conversation_stats_${category.name}'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.textPrimary.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(20)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                      const SizedBox(width: 6),
                      Text(
                        '${stats[category]}',
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class SharedMediaStrip extends StatelessWidget {
  const SharedMediaStrip({super.key, required this.media, required this.files, required this.holders, this.onOpenMessage});

  final List<ChatMessage> media;
  final List<ChatMessage> files;
  final List<String> holders;
  final ValueChanged<String>? onOpenMessage;

  @override
  Widget build(BuildContext context) {
    final shown = media.take(10).toList();
    return Column(
      key: const ValueKey('shared_media'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.perm_media_outlined, color: AppColors.neonCyan, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${tx(en: 'Shared media', pt: 'Mídias compartilhadas', es: 'Medios compartidos')} (${media.length + files.length})',
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            if (media.isNotEmpty || files.isNotEmpty)
              TextButton(
                key: const ValueKey('shared_media_all'),
                onPressed: () => showConversationMedia(context, media: media, files: files, holders: holders, onOpenMessage: onOpenMessage),
                child: Text(tx(en: 'See all', pt: 'Ver todas', es: 'Ver todas')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          Text(
            tx(en: 'No photos or videos in this chat yet.', pt: 'Nenhuma foto ou vídeo nesta conversa ainda.', es: 'Aún no hay fotos ni videos en este chat.'),
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          )
        else
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: shown.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => SizedBox(
                width: 84,
                child: _MediaTile(
                  key: ValueKey('shared_media_${shown[index].id}'),
                  message: shown[index],
                  holders: holders,
                  onTap: () => _open(context, media, shown[index], holders, onOpenMessage),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

void _open(BuildContext context, List<ChatMessage> media, ChatMessage message, List<String> holders, ValueChanged<String>? onOpenMessage) {
  final category = categoryOf(message);
  if (category == MediaCategory.photo || category == MediaCategory.video) {
    final shown = [
      for (final item in media.reversed)
        if (categoryOf(item) == MediaCategory.photo || categoryOf(item) == MediaCategory.video) item,
    ];
    FullScreenMediaViewer.open(
      context,
      photos: [for (final item in shown) item.attachment!],
      holders: [
        for (final item in shown) {item.senderId, ...holders}.toList(),
      ],
      initialIndex: shown.indexOf(message),
    );
    return;
  }
  if (onOpenMessage == null) return;
  Navigator.of(context).popUntil((route) => route.isFirst);
  onOpenMessage(message.id);
}

Future<void> showConversationMedia(
  BuildContext context, {
  required List<ChatMessage> media,
  required List<ChatMessage> files,
  required List<String> holders,
  ValueChanged<String>? onOpenMessage,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => Dialog(
    backgroundColor: AppColors.surfaceElevated,
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
      child: DefaultTabController(
        length: 2,
        child: Column(
          key: const ValueKey('conversation_media'),
          children: [
            Row(
              children: [
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    tx(en: 'All media', pt: 'Todas as mídias', es: 'Todo el contenido'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                const OpenMediaFolderButton(),
                IconButton(
                  tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                  icon: Icon(Icons.close, color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ],
            ),
            TabBar(
              indicatorColor: AppColors.neonCyan,
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textMuted,
              tabs: [
                Tab(
                  key: const ValueKey('conversation_media_tab'),
                  text: '${tx(en: 'Media', pt: 'Mídias', es: 'Medios')} (${media.length})',
                ),
                Tab(
                  key: const ValueKey('conversation_files_tab'),
                  text: '${tx(en: 'Files', pt: 'Arquivos', es: 'Archivos')} (${files.length})',
                ),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  if (media.isEmpty)
                    _Empty(tx(en: 'No photos or videos.', pt: 'Nenhuma foto ou vídeo.', es: 'Sin fotos ni videos.'))
                  else
                    LayoutBuilder(
                      builder: (context, constraints) => GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: constraints.maxWidth > 520 ? 5 : 3,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemCount: media.length,
                        itemBuilder: (context, index) => _MediaTile(
                          key: ValueKey('conversation_media_${media[index].id}'),
                          message: media[index],
                          holders: holders,
                          onTap: () => _open(context, media, media[index], holders, onOpenMessage),
                        ),
                      ),
                    ),
                  if (files.isEmpty)
                    _Empty(tx(en: 'No files or audio.', pt: 'Nenhum arquivo ou áudio.', es: 'Sin archivos ni audios.'))
                  else
                    ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: files.length,
                      itemBuilder: (context, index) {
                        final message = files[index];
                        final attachment = message.attachment!;
                        return ListTile(
                          key: ValueKey('conversation_file_${message.id}'),
                          leading: Icon(attachment.isAudio ? Icons.mic_none_rounded : Icons.insert_drive_file_outlined, color: AppColors.neonCyan),
                          title: Text(
                            attachment.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${_size(attachment.size)} · ${ChatTime.listLabel(message.sentAt)}',
                            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                          ),
                          onTap: () => _open(context, media, message, holders, onOpenMessage),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

String _size(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(0)} KB';
  return '$bytes B';
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
  );
}

class _MediaTile extends ConsumerWidget {
  const _MediaTile({super.key, required this.message, required this.holders, required this.onTap});

  final ChatMessage message;
  final List<String> holders;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachment = message.attachment!;
    final video = categoryOf(message) == MediaCategory.video;
    final preview = attachment.previewBytes;
    final Widget image;
    if (video) {
      image = preview != null ? Image.memory(preview, fit: BoxFit.cover, gaplessPlayback: true) : const ColoredBox(color: Colors.black26);
    } else {
      final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, {message.senderId, ...holders}.toList())));
      image = switch (bytes) {
        AsyncData(:final value) => Image.memory(value, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 320),
        _ => preview != null ? Image.memory(preview, fit: BoxFit.cover) : const ColoredBox(color: Colors.black26),
      };
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Material(
        color: Colors.black26,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              if (video) Center(child: Icon(Icons.play_circle_fill_rounded, color: AppColors.ink(0.7), size: 30)),
            ],
          ),
        ),
      ),
    );
  }
}
