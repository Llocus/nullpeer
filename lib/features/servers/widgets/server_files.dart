import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/attachment.dart';
import '../../chat/widgets/attachments.dart';
import '../models/server.dart';
import '../protocol/server_state.dart';
import '../providers/servers_providers.dart';
import 'server_panels.dart';

enum FileFilter { all, images, media, documents }

bool _matches(Attachment attachment, FileFilter filter) => switch (filter) {
  FileFilter.all => true,
  FileFilter.images => attachment.isImage,
  FileFilter.media => attachment.isAudio || Attachment.streamable(attachment.mime),
  FileFilter.documents => !attachment.isImage && !attachment.isAudio && !Attachment.streamable(attachment.mime),
};

Future<void> showServerFiles(BuildContext context, String serverId) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.sidePanel,
  isScrollControlled: true,
  builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.8,
    child: ServerFiles(serverId: serverId),
  ),
);

class ServerFiles extends ConsumerStatefulWidget {
  const ServerFiles({super.key, required this.serverId});

  final String serverId;

  @override
  ConsumerState<ServerFiles> createState() => _ServerFilesState();
}

class _ServerFilesState extends ConsumerState<ServerFiles> {
  FileFilter _filter = FileFilter.all;

  String _label(FileFilter filter) => switch (filter) {
    FileFilter.all => tx(en: 'All', pt: 'Tudo', es: 'Todo'),
    FileFilter.images => tx(en: 'Images', pt: 'Imagens', es: 'Imágenes'),
    FileFilter.media => tx(en: 'Audio and video', pt: 'Áudio e vídeo', es: 'Audio y video'),
    FileFilter.documents => tx(en: 'Documents', pt: 'Documentos', es: 'Documentos'),
  };

  @override
  Widget build(BuildContext context) {
    final node = ref.watch(serverNodeProvider(widget.serverId));
    if (node == null) return const SizedBox.shrink();
    final names = {for (final member in node.members) member.userId: member.displayName};
    final files = [
      for (final (channel, message) in node.files())
        if (_matches(message.attachment!, _filter)) (channel, message),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tx(en: 'Server files', pt: 'Arquivos do servidor', es: 'Archivos del servidor'),
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final filter in FileFilter.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('server_files_${filter.name}'),
                    label: Text(_label(filter)),
                    selected: _filter == filter,
                    selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: files.isEmpty
              ? Center(
                  child: Text(
                    tx(en: 'No files here yet.', pt: 'Nenhum arquivo por aqui ainda.', es: 'Aún no hay archivos aquí.'),
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                )
              : ListView.builder(
                  itemCount: files.length,
                  itemBuilder: (context, index) {
                    final (channel, message) = files[index];
                    final attachment = message.attachment!;
                    return _FileRow(
                      key: ValueKey('server_file_${attachment.blobId}'),
                      attachment: attachment,
                      channel: channel,
                      message: message,
                      author: names[message.author] ?? '#${message.author.substring(0, 6)}',
                      holders: node.holdersFor(message.author),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _FileRow extends ConsumerWidget {
  const _FileRow({super.key, required this.attachment, required this.channel, required this.message, required this.author, required this.holders});

  final Attachment attachment;
  final ServerChannel channel;
  final ServerMessage message;
  final String author;
  final List<String> holders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (icon, color) = switch (attachment) {
      _ when attachment.isImage => (Icons.image_outlined, Colors.green),
      _ when attachment.mime.startsWith('video/') => (Icons.video_collection_outlined, AppColors.neonCyan),
      _ when attachment.isAudio || attachment.mime.startsWith('audio/') => (Icons.headphones, Colors.cyan),
      _ => (Icons.insert_drive_file_outlined, Colors.grey),
    };
    return ListTile(
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, color: color),
      ),
      title: Text(
        attachment.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white),
      ),
      subtitle: Text(
        '${formatBytes(attachment.size)} · #${channel.name} · $author · ${clockOf(message.at)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          backgroundColor: AppColors.dialogBackground,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: BlobHolders(
              ids: holders,
              child: AttachmentView(attachment: attachment, mine: false),
            ),
          ),
        ),
      ),
      trailing: IconButton(
        key: ValueKey('server_file_save_${attachment.blobId}'),
        tooltip: tx(en: 'Download', pt: 'Baixar', es: 'Descargar'),
        icon: const Icon(Icons.download_rounded, color: Colors.white70),
        onPressed: () => saveAttachment(context, ref, attachment, holders: holders),
      ),
    );
  }
}
