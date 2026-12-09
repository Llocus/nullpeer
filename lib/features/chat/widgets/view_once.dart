import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../models/chat_message.dart';
import '../providers/chat_providers.dart';
import 'attachments.dart';
import 'voice_note.dart';

String viewOnceLabel() => tx(en: 'One-time view', pt: 'Visualização única', es: 'Visualización única');

Future<void> showViewOnce(BuildContext context, ChatMessage message, List<String> holders) async {
  final media = ProviderScope.containerOf(context).read(mediaServiceProvider);
  final attachment = message.attachment;
  if (attachment == null) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        title: Text(viewOnceLabel(), style: const TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(message.text, style: const TextStyle(color: Colors.white, fontSize: 18)),
        actions: [
          FilledButton(
            key: const ValueKey('view_once_close'),
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
          ),
        ],
      ),
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await media.download(attachment, holders: holders, persist: false);
    if (!context.mounted) return;
    if (attachment.isImage) {
      await showImageViewer(context, attachment, bytes, allowSave: false);
    } else if (attachment.isAudio) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Text(viewOnceLabel(), style: const TextStyle(color: Colors.white, fontSize: 16)),
          content: BlobHolders(
            ids: holders,
            child: VoiceNote(attachment: attachment, mine: false),
          ),
          actions: [
            FilledButton(
              key: const ValueKey('view_once_close'),
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
            ),
          ],
        ),
      );
    }
  } on Exception catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(mediaError(error))));
  } finally {
    media.forget(attachment);
  }
}

class ViewOnceBubble extends StatelessWidget {
  const ViewOnceBubble({super.key, required this.message, required this.mine, this.onOpen});

  final ChatMessage message;
  final bool mine;
  final VoidCallback? onOpen;

  IconData get _icon => switch (message.attachment?.kind) {
    AttachmentKind.image => Icons.photo_camera_outlined,
    AttachmentKind.audio => Icons.mic_none_rounded,
    _ => Icons.chat_bubble_outline_rounded,
  };

  String get _action => switch (message.attachment?.kind) {
    AttachmentKind.image => tx(en: 'Photo · tap to view', pt: 'Foto · toque para ver', es: 'Foto · toca para ver'),
    AttachmentKind.audio => tx(en: 'Audio · tap to listen', pt: 'Áudio · toque para ouvir', es: 'Audio · toca para escuchar'),
    _ => tx(en: 'Tap to view · once', pt: 'Toque para ver · uma vez', es: 'Toca para ver · una vez'),
  };

  @override
  Widget build(BuildContext context) {
    final active = onOpen != null;
    final caption = mine
        ? (message.viewed ? tx(en: 'Viewed', pt: 'Visualizada', es: 'Vista') : tx(en: 'Sent', pt: 'Enviada', es: 'Enviada'))
        : (message.viewed ? tx(en: 'Opened', pt: 'Aberta', es: 'Abierta') : _action);
    final accent = active ? AppColors.neonCyan : AppColors.textMuted;
    return Semantics(
      button: active,
      label: '${viewOnceLabel()}, $caption',
      child: InkWell(
        key: ValueKey('view_once_${message.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Container(
          constraints: const BoxConstraints(minWidth: 240, maxWidth: 300),
          padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: active ? 0.20 : 0.08),
                AppColors.surface,
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
            boxShadow: active ? [BoxShadow(color: AppColors.neonCyan.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 2))] : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.18), shape: BoxShape.circle),
                child: Icon(message.viewed ? Icons.visibility_off_outlined : _icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      viewOnceLabel(),
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      caption,
                      style: TextStyle(color: active ? AppColors.neonCyan : AppColors.textMuted, fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
