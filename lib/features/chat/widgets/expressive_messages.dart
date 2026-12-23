import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../models/message_content.dart';
import '../providers/chat_providers.dart';
import 'attachments.dart';
import 'builtin_stickers.dart';

String stickerLabel() => tx(en: 'Sticker', pt: 'Figurinha', es: 'Sticker');

class StickerMessage extends ConsumerWidget {
  const StickerMessage({super.key, required this.content, required this.attachment, this.onSave, this.size = StickerMessage.defaultSize});

  final double size;
  final StickerContent content;
  final Attachment? attachment;
  final VoidCallback? onSave;

  static const defaultSize = 170.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final builtin = content.builtin == null ? null : builtinSticker(content.builtin!);
    final Widget art;
    if (builtin != null) {
      art = BuiltinStickerArt(sticker: builtin, size: size);
    } else if (attachment != null) {
      art = BlobImage(attachment: attachment!, width: size, height: size, fit: BoxFit.contain);
    } else {
      art = _Missing(size: size);
    }
    return Semantics(
      label: builtin?.name ?? stickerLabel(),
      button: true,
      child: InkWell(
        key: const ValueKey('sticker_message'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _expand(context, art),
        child: Padding(padding: const EdgeInsets.all(4), child: art),
      ),
    );
  }

  Future<void> _expand(BuildContext context, Widget art) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(dimension: 260, child: FittedBox(child: art)),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onSave != null) ...[
                FilledButton.icon(
                  key: const ValueKey('sticker_save'),
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    onSave!();
                  },
                  icon: const Icon(Icons.star_rounded),
                  label: Text(tx(en: 'Save to my stickers', pt: 'Salvar nas minhas figurinhas', es: 'Guardar en mis stickers')),
                ),
                const SizedBox(width: 8),
              ],
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class GifMessage extends ConsumerWidget {
  const GifMessage({super.key, required this.content, required this.attachment});

  final GifContent content;
  final Attachment attachment;

  static const width = 250.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratio = attachment.width > 0 && attachment.height > 0 ? attachment.height / attachment.width : 0.75;
    final height = (width * ratio).clamp(90.0, 340.0);
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    return Semantics(
      label: content.title.isEmpty ? 'GIF' : 'GIF, ${content.title}',
      button: true,
      child: Container(
        key: const ValueKey('gif_message'),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.1), width: 0.5),
        ),
        padding: const EdgeInsets.all(4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              BlobImage(attachment: attachment, width: width, height: height, fit: BoxFit.cover),
              const Positioned(left: 6, bottom: 6, child: GifBadge()),
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: bytes.hasValue ? () => showImageViewer(context, attachment, bytes.value!) : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class GifBadge extends StatelessWidget {
  const GifBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(4)),
    child: Text(
      'GIF',
      style: TextStyle(color: AppColors.textPrimary, fontSize: 9, fontWeight: FontWeight.bold),
    ),
  );
}

class BlobImage extends ConsumerWidget {
  const BlobImage({super.key, required this.attachment, required this.width, required this.height, this.fit = BoxFit.cover});

  final Attachment attachment;
  final double width;
  final double height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    final preview = attachment.previewBytes;
    return SizedBox(
      width: width,
      height: height,
      child: switch (bytes) {
        AsyncData(:final value) => Image.memory(
          value,
          width: width,
          height: height,
          fit: fit,
          gaplessPlayback: true,
          cacheWidth: (width * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1) * 2).ceil(),
        ),
        AsyncError(:final error) => Tooltip(
          message: mediaError(error),
          child: _Missing(size: width < height ? width : height),
        ),
        _ => Stack(
          alignment: Alignment.center,
          children: [
            if (preview != null)
              Positioned.fill(
                child: Image.memory(preview, fit: fit, filterQuality: FilterQuality.medium),
              ),
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.neonCyan)),
          ],
        ),
      },
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: Icon(Icons.sticky_note_2_outlined, color: AppColors.ink(0.24), size: size * 0.3),
    ),
  );
}
