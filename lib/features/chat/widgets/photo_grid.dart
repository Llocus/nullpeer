import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../settings/providers/appearance_provider.dart';
import '../models/chat_message.dart';
import '../models/attachment.dart';
import '../models/photo_grouping.dart';
import '../providers/chat_providers.dart';
import 'attachments.dart';
import 'conversation_gallery.dart';
import 'copy_image.dart';
import 'fullscreen_media_viewer.dart';

class PhotoGrid extends ConsumerWidget {
  const PhotoGrid({required this.messages, super.key});

  final List<ChatMessage> messages;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = messages.length;
    final visible = total > maxPhotosInClosedGrid ? maxPhotosInClosedGrid : total;
    final overflow = total - visible;
    final columns = visible == 1 ? 1 : 2;
    final rows = ((visible + (overflow > 0 ? 1 : 0)) / columns).ceil();
    final tile = (120.0 * ref.watch(mediaScaleProvider)).clamp(80.0, MediaQuery.sizeOf(context).width * 0.36).toDouble();
    final gap = 4.0;
    final width = columns * tile + (columns - 1) * gap;
    final height = rows * tile + (rows - 1) * gap;

    return SizedBox(
      width: width,
      height: height,
      child: GridView.count(
        crossAxisCount: columns,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
        childAspectRatio: 1,
        padding: EdgeInsets.zero,
        children: [
          for (var i = 0; i < visible; i++) _PhotoTile(message: messages[i], allMessages: messages, index: i),
          if (overflow > 0) _OverflowTile(count: overflow, onTap: () => _openFrom(context, messages, visible)),
        ],
      ),
    );
  }
}

class _OverflowTile extends StatelessWidget {
  const _OverflowTile({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const ValueKey('grid_more'),
      borderRadius: BorderRadius.circular(12),
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Ink(
        decoration: BoxDecoration(
          color: AppColors.bubbleFriend,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Center(
          child: Text(
            '+$count',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
      ),
    );
  }
}

class _VideoCover extends StatelessWidget {
  const _VideoCover({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final preview = attachment.previewBytes;
    const plain = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0E3A44), Color(0xFF0A1418)]),
      ),
    );
    return Stack(
      key: ValueKey('grid_video_${attachment.blobId}'),
      fit: StackFit.expand,
      children: [
        if (preview == null) plain else Image.memory(preview, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => plain),
        const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 40)),
      ],
    );
  }
}

class _PhotoTile extends ConsumerWidget {
  const _PhotoTile({required this.message, required this.allMessages, required this.index});

  final ChatMessage message;
  final List<ChatMessage> allMessages;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachment = message.attachment;
    if (attachment == null) {
      return const SizedBox.shrink();
    }
    if (isGroupableVideo(message)) return _frame(() => _openFrom(context, allMessages, index), _VideoCover(attachment: attachment));
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    final preview = attachment.previewBytes;
    final Widget image = switch (bytes) {
      AsyncData(:final value) => Image.memory(
        value,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: 480,
        errorBuilder: (_, _, _) => Icon(Icons.broken_image_rounded, color: AppColors.ink(0.38), size: 40),
      ),
      AsyncError() => Icon(Icons.broken_image_rounded, color: AppColors.ink(0.38), size: 40),
      _ => preview != null ? Image.memory(preview, fit: BoxFit.cover) : Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neonCyan)),
    };
    if (!bytes.hasValue) return _frame(null, image);
    return CopyImage(bytes: () async => bytes.value, child: _frame(() => _openFrom(context, allMessages, index), image));
  }

  static Widget _frame(VoidCallback? onTap, Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Material(
      color: Colors.transparent,
      child: InkWell(mouseCursor: SystemMouseCursors.click, onTap: onTap, child: child),
    ),
  );
}

void _openFrom(BuildContext context, List<ChatMessage> messages, int index) {
  final photos = messages.map((message) => message.attachment).whereType<Attachment>().toList();
  final gallery = ConversationGallery.maybeOf(context)?.photos();
  final start = gallery?.photos.indexOf(photos[index]) ?? -1;
  if (gallery == null || start < 0) {
    FullScreenMediaViewer.open(context, photos: photos, initialIndex: index);
    return;
  }
  FullScreenMediaViewer.open(context, photos: gallery.photos, holders: gallery.holders, initialIndex: start);
}
