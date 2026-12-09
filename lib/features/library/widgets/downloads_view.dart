import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/services/media_service.dart';
import '../../chat/widgets/attachments.dart';
import '../models/library_item.dart';
import '../providers/library_providers.dart';
import 'media_icon.dart';

String downloadStateLabel(DownloadEntry entry) => switch (entry.state) {
  DownloadState.downloading =>
    entry.received == 0
        ? tx(en: 'Waiting for the sender...', pt: 'Aguardando quem enviou...', es: 'Esperando a quien lo envió...')
        : tx(en: 'Downloading', pt: 'Baixando', es: 'Descargando'),
  DownloadState.done => tx(en: 'Done', pt: 'Concluído', es: 'Completado'),
  DownloadState.cancelled => tx(en: 'Cancelled', pt: 'Cancelado', es: 'Cancelado'),
  DownloadState.failed =>
    entry.error == 'ERR_MEDIA_TAMPERED'
        ? tx(en: 'Failed the integrity check', pt: 'Falhou na verificação de integridade', es: 'No pasó la verificación de integridad')
        : tx(en: 'Failed · sender offline', pt: 'Falhou · remetente offline', es: 'Falló · remitente desconectado'),
};

class DownloadsView extends ConsumerWidget {
  const DownloadsView({super.key, this.showHeader = true});

  final bool showHeader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadsProvider);
    final controller = ref.read(downloadsProvider.notifier);
    final finished = downloads.any((entry) => entry.state != DownloadState.downloading);
    return Container(
      color: AppColors.mainBackground,
      child: Column(
        children: [
          if (showHeader)
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.download_rounded, color: AppColors.neonCyan),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tx(en: 'Downloads', pt: 'Downloads', es: 'Descargas'),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (finished)
                    TextButton.icon(
                      key: const ValueKey('downloads_clear'),
                      onPressed: controller.clearFinished,
                      icon: const Icon(Icons.clear_all_rounded, size: 18),
                      label: Text(tx(en: 'Clear finished', pt: 'Limpar concluídos', es: 'Limpiar completados')),
                    ),
                ],
              ),
            )
          else if (finished)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('downloads_clear'),
                onPressed: controller.clearFinished,
                icon: const Icon(Icons.clear_all_rounded, size: 18),
                label: Text(tx(en: 'Clear finished', pt: 'Limpar concluídos', es: 'Limpiar completados')),
              ),
            ),
          Expanded(
            child: downloads.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.download_done_rounded, size: 56, color: AppColors.textMuted),
                          const SizedBox(height: 12),
                          Text(
                            tx(en: 'No downloads yet', pt: 'Nenhum download ainda', es: 'Aún no hay descargas'),
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tx(
                              en: 'Files received from friends come straight from their device and show up here while they download.',
                              pt: 'Os arquivos recebidos vêm direto do aparelho dos amigos e aparecem aqui enquanto baixam.',
                              es: 'Los archivos recibidos llegan directo del dispositivo de tus amigos y aparecen aquí mientras se descargan.',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: downloads.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.border, indent: 72),
                    itemBuilder: (context, index) {
                      final entry = downloads[index];
                      final attachment = entry.attachment;
                      final active = entry.state == DownloadState.downloading;
                      return ListTile(
                        key: ValueKey('download_${attachment.blobId}'),
                        leading: MediaIcon(kind: mediaKindOf(attachment)),
                        title: Text(
                          attachment.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            if (active)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: entry.received == 0 ? null : entry.progress,
                                  minHeight: 4,
                                  color: AppColors.neonCyan,
                                  backgroundColor: Colors.white12,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              active && entry.received > 0
                                  ? '${formatBytes(entry.received)} / ${formatBytes(attachment.size)} · ${downloadStateLabel(entry)}'
                                  : '${formatBytes(attachment.size)} · ${downloadStateLabel(entry)}',
                              style: TextStyle(color: entry.state == DownloadState.failed ? AppColors.neonRed : AppColors.textMuted, fontSize: 12),
                            ),
                          ],
                        ),
                        trailing: active
                            ? IconButton(
                                key: ValueKey('download_cancel_${attachment.blobId}'),
                                tooltip: tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar'),
                                icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                                onPressed: () => controller.cancel(attachment.blobId),
                              )
                            : entry.state == DownloadState.done
                            ? const Icon(Icons.check_circle_rounded, color: AppColors.neonGreen)
                            : IconButton(
                                key: ValueKey('download_retry_${attachment.blobId}'),
                                tooltip: tx(en: 'Try again', pt: 'Tentar de novo', es: 'Reintentar'),
                                icon: const Icon(Icons.refresh_rounded, color: AppColors.neonCyan),
                                onPressed: () => controller.retry(attachment.blobId),
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
