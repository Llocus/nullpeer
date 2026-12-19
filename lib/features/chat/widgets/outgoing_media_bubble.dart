import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../providers/outgoing_media.dart';
import 'attachments.dart';

class OutgoingMediaBubble extends ConsumerWidget {
  const OutgoingMediaBubble({super.key, required this.item});

  final OutgoingMedia item;

  static const width = 250.0;
  static const height = 190.0;

  String _label() {
    final percent = item.progress == null ? '' : ' ${(item.progress! * 100).round()}%';
    return switch (item.stage) {
      OutgoingStage.preparing => tx(en: 'Preparing…', pt: 'Preparando…', es: 'Preparando…'),
      OutgoingStage.compressing => tx(en: 'Compressing$percent', pt: 'Comprimindo$percent', es: 'Comprimiendo$percent'),
      OutgoingStage.sending => tx(en: 'Sending…', pt: 'Enviando…', es: 'Enviando…'),
      OutgoingStage.failed => item.error == null ? txError('ERR_UNKNOWN') : mediaError(item.error!),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = item.stage == OutgoingStage.failed;
    final thumbnail = item.thumbnail;
    final visual = item.isImage || item.isVideo;
    final controller = ref.read(outgoingMediaProvider.notifier);
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Container(
          key: ValueKey('outgoing_${item.id}'),
          width: width,
          height: visual ? height : null,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.ink(0.12)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (thumbnail != null)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.55,
                    child: Image.memory(
                      thumbnail,
                      fit: BoxFit.cover,
                      cacheWidth: (width * 2).round(),
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                  ),
                )
              else if (visual)
                Icon(item.isVideo ? Icons.movie_rounded : Icons.image_rounded, size: 56, color: AppColors.ink(0.16)),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!failed)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(value: item.progress, strokeWidth: 3, color: AppColors.neonCyan, backgroundColor: AppColors.ink(0.12)),
                      )
                    else
                      Icon(Icons.error_outline_rounded, color: AppColors.neonRed, size: 32),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        visual ? _label() : '${item.name}\n${_label()}',
                        key: ValueKey('outgoing_label_${item.id}'),
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (failed) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            key: ValueKey('outgoing_retry_${item.id}'),
                            onPressed: () => controller.retry(item.id),
                            child: Text(tx(en: 'Try again', pt: 'Tentar de novo', es: 'Reintentar')),
                          ),
                          TextButton(
                            key: ValueKey('outgoing_dismiss_${item.id}'),
                            onPressed: () => controller.dismiss(item.id),
                            child: Text(tx(en: 'Discard', pt: 'Descartar', es: 'Descartar')),
                          ),
                        ],
                      ),
                    ],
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
