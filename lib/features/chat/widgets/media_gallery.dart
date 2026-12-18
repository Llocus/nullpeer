import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../services/gallery_source.dart';

class GalleryResult {
  final List<File> files;
  final bool openSystemPicker;
  const GalleryResult({this.files = const [], this.openSystemPicker = false});
}

class MediaGallery extends StatefulWidget {
  final GallerySource source;
  final int maxSelected;
  const MediaGallery({super.key, required this.source, this.maxSelected = 10});

  static Future<GalleryResult?> open(BuildContext context, {required GallerySource source, int maxSelected = 10}) async {
    return showModalBottomSheet<GalleryResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MediaGallery(source: source, maxSelected: maxSelected),
    );
  }

  @override
  State<MediaGallery> createState() => _MediaGalleryState();
}

class _MediaGalleryState extends State<MediaGallery> {
  static const int _perPage = 90;

  final List<GalleryItem> _items = [];
  final List<String> _selected = [];
  final ScrollController _scroll = ScrollController();
  GalleryAccess? _access;
  bool _loading = false;
  bool _done = false;
  bool _sending = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
        _loadMore();
      }
    });
    _start();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final a = await widget.source.requestAccess();
    if (!mounted) return;
    setState(() => _access = a);
    if (a != GalleryAccess.denied) await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    _loading = true;
    try {
      final newItems = await widget.source.recent(page: _page, size: _perPage);
      if (!mounted) return;
      setState(() {
        _items.addAll(newItems);
        _page++;
        if (newItems.length < _perPage) _done = true;
      });
    } catch (_) {
      if (mounted) setState(() => _done = true);
    } finally {
      _loading = false;
    }
  }

  void _toggle(GalleryItem item) {
    setState(() {
      if (_selected.contains(item.id)) {
        _selected.remove(item.id);
      } else if (_selected.length < widget.maxSelected) {
        _selected.add(item.id);
      }
    });
  }

  Future<void> _send() async {
    if (_selected.isEmpty || _sending) return;
    setState(() => _sending = true);
    final byId = {for (final i in _items) i.id: i};
    final files = <File>[];
    for (final id in _selected) {
      final f = await byId[id]?.file();
      if (f != null) files.add(f);
    }
    if (!mounted) return;
    Navigator.pop(context, GalleryResult(files: files));
  }

  @override
  Widget build(BuildContext context) {
    final n = _selected.length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('galeria_fechar'),
                icon: const Icon(Icons.close_rounded),
                tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text(
                  n == 0
                      ? tx(en: 'Recent', pt: 'Recentes', es: 'Recientes')
                      : tx(en: '$n selected', pt: '$n selecionada${n == 1 ? '' : 's'}', es: '$n seleccionada${n == 1 ? '' : 's'}'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('galeria_outras_pastas'),
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(tx(en: 'Folders', pt: 'Pastas', es: 'Carpetas')),
                onPressed: () => Navigator.pop(context, const GalleryResult(openSystemPicker: true)),
              ),
            ],
          ),
        ),
        Expanded(child: _body()),
        if (n > 0)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const ValueKey('galeria_enviar'),
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                  label: Text(tx(en: 'Send ($n)', pt: 'Enviar ($n)', es: 'Enviar ($n)')),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _body() {
    if (_access == null) return const Center(child: CircularProgressIndicator());
    if (_access == GalleryAccess.denied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.photo_library_outlined, size: 48, color: Colors.white54),
              const SizedBox(height: 12),
              Text(
                tx(
                  en: 'No gallery access. Allow photos and videos to pick recent ones here, or use "Folders".',
                  pt: 'Sem acesso à galeria. Libere fotos e vídeos para escolher as recentes aqui, ou use "Pastas".',
                  es: 'Sin acceso a la galería. Permite fotos y videos para elegir los recientes aquí, o usa "Carpetas".',
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('galeria_liberar'),
                onPressed: () => widget.source.openSettings(),
                child: Text(tx(en: 'Open settings', pt: 'Abrir configurações', es: 'Abrir ajustes')),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty && _done) {
      return Center(
        child: Text(tx(en: 'No photos or videos', pt: 'Nenhuma foto ou vídeo', es: 'Sin fotos ni videos')),
      );
    }
    return GridView.builder(
      key: const ValueKey('galeria_grade'),
      controller: _scroll,
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
      itemCount: _items.length,
      itemBuilder: (_, i) {
        final item = _items[i];
        final order = _selected.indexOf(item.id);
        return GalleryTile(key: ValueKey('galeria_item_${item.id}'), item: item, order: order < 0 ? null : order + 1, onTap: () => _toggle(item));
      },
    );
  }
}

class GalleryTile extends StatefulWidget {
  final GalleryItem item;
  final int? order;
  final VoidCallback onTap;
  const GalleryTile({super.key, required this.item, required this.order, required this.onTap});

  @override
  State<GalleryTile> createState() => _GalleryTileState();
}

class _GalleryTileState extends State<GalleryTile> {
  late final Future<Uint8List?> _thumb = widget.item.thumbnail(300);

  String _time(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final marked = widget.order != null;
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: _thumb,
            builder: (_, s) =>
                s.data == null ? const ColoredBox(color: Colors.black26) : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 300),
          ),
          if (marked) Container(color: Colors.black38),
          if (widget.item.isVideo)
            Positioned(
              left: 4,
              bottom: 4,
              child: Row(
                children: [
                  const Icon(Icons.videocam_rounded, size: 14, color: Colors.white),
                  const SizedBox(width: 2),
                  Text(
                    _time(widget.item.duration),
                    style: const TextStyle(color: Colors.white, fontSize: 11, shadows: [Shadow(blurRadius: 3)]),
                  ),
                ],
              ),
            ),
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: marked ? AppColors.neonCyan : Colors.black26,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: marked
                  ? Text(
                      '${widget.order}',
                      key: const ValueKey('galeria_ordem'),
                      style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.bold),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
