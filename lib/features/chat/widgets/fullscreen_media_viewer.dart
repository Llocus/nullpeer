import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import 'attachments.dart';
import 'copy_image.dart';
import 'media_player_card.dart';
import 'tap_away_image.dart';

class MediaStripVisible extends Notifier<bool> {
  static const _key = 'nullpeer.media_strip_visible';

  @override
  bool build() {
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    final stored = (await SharedPreferences.getInstance()).getBool(_key);
    if (stored != null && ref.mounted) state = stored;
  }

  Future<void> toggle() async {
    state = !state;
    await (await SharedPreferences.getInstance()).setBool(_key, state);
  }
}

final mediaStripVisibleProvider = NotifierProvider<MediaStripVisible, bool>(MediaStripVisible.new);

class FullScreenMediaViewer extends ConsumerStatefulWidget {
  const FullScreenMediaViewer({super.key, required this.photos, this.holders, this.initialIndex = 0});

  final List<Attachment> photos;
  final List<List<String>>? holders;
  final int initialIndex;

  static const barHeight = 56.0;

  static Future<void> open(BuildContext context, {required List<Attachment> photos, List<List<String>>? holders, int initialIndex = 0}) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
      barrierColor: Colors.black.withValues(alpha: 0.8),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim1, anim2) => FullScreenMediaViewer(photos: photos, holders: holders, initialIndex: initialIndex),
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
  ConsumerState<FullScreenMediaViewer> createState() => _FullScreenMediaViewerState();
}

class _FullScreenMediaViewerState extends ConsumerState<FullScreenMediaViewer> {
  static const thumbSide = 56.0;
  static const thumbGap = 8.0;
  static const stripHeight = thumbSide + 20;
  static const sideButtons = 64.0;
  static const wideFrom = 700.0;

  late PageController _pageController;
  final ScrollController _strip = ScrollController();
  int _current = 0;

  List<String> _holdersAt(int i) {
    final holders = widget.holders;
    return holders != null && i < holders.length ? holders[i] : const [];
  }

  void _goTo(int i) {
    if (i < 0 || i >= widget.photos.length) return;
    _pageController.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  void _jumpTo(int i) {
    if (i < 0 || i >= widget.photos.length || i == _current) return;
    if ((i - _current).abs() > 1) {
      _pageController.jumpToPage(i);
    } else {
      _goTo(i);
    }
  }

  void _centerStrip({bool animate = true}) {
    if (!_strip.hasClients) return;
    final target = (_current * (thumbSide + thumbGap)).clamp(0.0, _strip.position.maxScrollExtent);
    if (animate) {
      unawaited(_strip.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut));
    } else {
      _strip.jumpTo(target);
    }
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_strip.hasClients || event.scrollDelta.dx != 0) return;
    final position = _strip.position;
    _strip.jumpTo((position.pixels + event.scrollDelta.dy).clamp(0.0, position.maxScrollExtent));
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
    _current = widget.initialIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerStrip(animate: false);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _strip.dispose();
    super.dispose();
  }

  Widget _thumbnails(List<Attachment> photos) {
    const extent = thumbSide + thumbGap;
    return Container(
      key: const ValueKey('fullscreen_media_strip'),
      height: stripHeight,
      color: Colors.black.withValues(alpha: 0.6),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = ((constraints.maxWidth - extent) / 2).clamp(0.0, double.infinity);
          return Listener(
            onPointerSignal: _wheel,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
              child: ListView.builder(
                controller: _strip,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: side),
                itemExtent: extent,
                itemCount: photos.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: thumbGap / 2),
                  child: BlobHolders(
                    ids: _holdersAt(i),
                    child: _Thumbnail(key: ValueKey('fullscreen_media_thumb_$i'), attachment: photos[i], selected: i == _current, onTap: () => _jumpTo(i)),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final multiple = photos.length > 1;
    final stripVisible = ref.watch(mediaStripVisibleProvider);
    final showStrip = multiple && stripVisible;
    final media = MediaQuery.of(context);
    final side = multiple && media.size.width >= wideFrom ? sideButtons : 0.0;
    final clear = EdgeInsets.fromLTRB(
      media.padding.left + side,
      media.padding.top + FullScreenMediaViewer.barHeight,
      media.padding.right + side,
      media.padding.bottom + FullScreenMediaViewer.barHeight + (showStrip ? stripHeight : 0),
    );
    return Scaffold(
      key: const ValueKey('fullscreen_media_scaffold'),
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _pageController,
              itemCount: photos.length,
              onPageChanged: (i) {
                setState(() => _current = i);
                _centerStrip();
              },
              itemBuilder: (context, i) => BlobHolders(
                ids: _holdersAt(i),
                child: photos[i].isImage ? _PhotoPage(attachment: photos[i], clear: clear) : _VideoPage(attachment: photos[i], clear: clear),
              ),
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
          ],
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                height: FullScreenMediaViewer.barHeight,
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
            key: const ValueKey('fullscreen_media_controls'),
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showStrip) _thumbnails(photos),
                  Container(
                    height: FullScreenMediaViewer.barHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    color: Colors.black45,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (multiple)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '${_current + 1} / ${photos.length}',
                              key: const ValueKey('fullscreen_media_counter'),
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        IconButton(
                          key: const ValueKey('fullscreen_media_save'),
                          tooltip: tx(en: 'Save', pt: 'Salvar', es: 'Guardar'),
                          icon: const Icon(Icons.download_rounded, color: Colors.white),
                          onPressed: () => saveAttachment(context, ref, photos[_current], holders: _holdersAt(_current)),
                        ),
                        if (multiple)
                          IconButton(
                            key: const ValueKey('fullscreen_media_strip_toggle'),
                            tooltip: stripVisible
                                ? tx(en: 'Hide media strip', pt: 'Ocultar barra de mídias', es: 'Ocultar barra de medios')
                                : tx(en: 'Show media strip', pt: 'Mostrar barra de mídias', es: 'Mostrar barra de medios'),
                            icon: Icon(stripVisible ? Icons.view_carousel_rounded : Icons.view_carousel_outlined, color: Colors.white),
                            onPressed: () {
                              unawaited(ref.read(mediaStripVisibleProvider.notifier).toggle());
                              if (!stripVisible) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) _centerStrip(animate: false);
                                });
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends ConsumerWidget {
  const _Thumbnail({super.key, required this.attachment, required this.selected, required this.onTap});

  final Attachment attachment;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = attachment.previewBytes;
    final Widget image;
    if (attachment.isImage) {
      final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
      image = switch (bytes) {
        AsyncData(:final value) => Image.memory(value, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 160),
        AsyncError() => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 24),
        _ => preview != null ? Image.memory(preview, fit: BoxFit.cover, gaplessPlayback: true) : const SizedBox.shrink(),
      };
    } else {
      image = Stack(
        fit: StackFit.expand,
        children: [
          if (preview != null) Image.memory(preview, fit: BoxFit.cover, gaplessPlayback: true) else const ColoredBox(color: Colors.black54),
          const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 22)),
        ],
      );
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: Colors.white10,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? AppColors.neonGreen : Colors.transparent, width: 2),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: selected ? 1 : 0.55,
              child: SizedBox.expand(child: image),
            ),
          ),
        ),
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
  const _PhotoPage({required this.attachment, required this.clear});

  final Attachment attachment;
  final EdgeInsets clear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(attachment, BlobHolders.of(context))));
    return bytes.when(
      data: (b) => CopyImage(
        bytes: () async => b,
        child: TapAwayImage(bytes: b, padding: clear, onDismiss: () => Navigator.of(context).pop()),
      ),
      loading: () => const Center(child: CircularProgressIndicator(color: Colors.white)),
      error: (e, _) => const Center(child: Icon(Icons.broken_image_rounded, color: Colors.white70, size: 64)),
    );
  }
}

class _VideoPage extends StatelessWidget {
  const _VideoPage({required this.attachment, required this.clear});

  final Attachment attachment;
  final EdgeInsets clear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(64, clear.top + 12, 64, clear.bottom + 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: SizedBox.expand(
            child: FittedBox(
              child: MediaPlayerCard(key: ValueKey('fullscreen_media_video_${attachment.blobId}'), attachment: attachment, mine: false),
            ),
          ),
        ),
      ),
    );
  }
}
