import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import 'attachments.dart';

class FullScreenMediaViewer extends StatefulWidget {
  const FullScreenMediaViewer({super.key, required this.photos, this.initialIndex = 0});

  final List<Attachment> photos;
  final int initialIndex;

  static Future<void> open(BuildContext context, {required List<Attachment> photos, int initialIndex = 0}) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
      barrierColor: Colors.black.withValues(alpha: 0.8),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) => FullScreenMediaViewer(photos: photos, initialIndex: initialIndex),
      transitionBuilder: (ctx, anim, secondaryAnim, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<FullScreenMediaViewer> createState() => _FullScreenMediaViewerState();
}

class _FullScreenMediaViewerState extends State<FullScreenMediaViewer> {
  late PageController _pageController;
  int _current = 0;

  void _goTo(int i) {
    if (i < 0 || i >= widget.photos.length) return;
    _pageController.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
    _current = widget.initialIndex;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Scaffold(
      key: const ValueKey('fullscreen_media_scaffold'),
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _pageController,
              itemCount: photos.length,
              onPageChanged: (i) => setState(() => _current = i),
              itemBuilder: (context, i) => _PhotoPage(attachment: photos[i]),
            ),
          ),
          if (photos.length > 1) ...[
            if (_current > 0)
              Positioned(
                left: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _ChevronButton(
                    key: const ValueKey('fullscreen_media_prev'),
                    icon: Icons.chevron_left_rounded,
                    tooltip: tx(en: 'Previous photo', pt: 'Foto anterior', es: 'Foto anterior'),
                    onTap: () => _goTo(_current - 1),
                  ),
                ),
              ),
            if (_current < photos.length - 1)
              Positioned(
                right: 8,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _ChevronButton(
                    key: const ValueKey('fullscreen_media_next'),
                    icon: Icons.chevron_right_rounded,
                    tooltip: tx(en: 'Next photo', pt: 'Próxima foto', es: 'Foto siguiente'),
                    onTap: () => _goTo(_current + 1),
                  ),
                ),
              ),
            Positioned(
              bottom: 20,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Center(
                  child: Container(
                    key: const ValueKey('fullscreen_media_counter'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(16)),
                    child: Text(
                      '${_current + 1} / ${photos.length}',
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
          ],
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.black45,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        photos[_current].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('fullscreen_media_close'),
                      tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.black45,
                child: Consumer(
                  builder: (context, ref, _) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          key: const ValueKey('fullscreen_media_save'),
                          tooltip: tx(en: 'Save', pt: 'Salvar', es: 'Guardar'),
                          icon: const Icon(Icons.download_rounded, color: Colors.white),
                          onPressed: () => saveAttachment(context, ref, photos[_current]),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChevronButton extends StatelessWidget {
  const _ChevronButton({super.key, required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon, color: Colors.white),
        tooltip: tooltip,
        onPressed: onTap,
      ),
    );
  }
}

class _PhotoPage extends ConsumerWidget {
  const _PhotoPage({required this.attachment});

  final Attachment attachment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    return Center(
      child: bytes.when(
        data: (b) => InteractiveViewer(panEnabled: true, maxScale: 6, child: Image.memory(b, fit: BoxFit.contain)),
        loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
        error: (e, _) => const Center(child: Icon(Icons.broken_image_rounded, color: Colors.white70, size: 64)),
      ),
    );
  }
}
