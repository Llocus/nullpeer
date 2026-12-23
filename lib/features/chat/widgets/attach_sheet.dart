import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../services/gallery_source.dart';
import 'attachments.dart';
import 'media_gallery.dart';

bool get attachSheetPreferred => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class AttachPick {
  const AttachPick.source(AttachmentSource this.source) : files = const [];
  const AttachPick.files(this.files) : source = null;

  final AttachmentSource? source;
  final List<File> files;
}

class AttachSheet extends StatefulWidget {
  const AttachSheet({super.key, required this.source, required this.actions, this.camera = true, this.maxSelected = maxPickedMedia, this.onSelected});

  final GallerySource source;
  final ValueChanged<File>? onSelected;
  final List<AttachmentAction> actions;
  final bool camera;
  final int maxSelected;

  static Future<AttachPick?> open(
    BuildContext context, {
    required GallerySource source,
    bool viewOnce = false,
    bool allowViewOnce = true,
    bool allowActivity = false,
    bool camera = true,
    bool? hd,
    ValueChanged<File>? onSelected,
  }) => showModalBottomSheet<AttachPick>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => AttachSheet(
      source: source,
      camera: camera,
      onSelected: onSelected,
      actions: attachmentActions(viewOnce: viewOnce, allowViewOnce: allowViewOnce, allowActivity: allowActivity, camera: false, hd: hd),
    ),
  );

  @override
  State<AttachSheet> createState() => _AttachSheetState();
}

class _AttachSheetState extends State<AttachSheet> {
  static const _perPage = 60;

  final List<GalleryItem> _items = [];
  final List<String> _selected = [];
  final Map<String, Future<File?>> _files = {};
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
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) unawaited(_loadMore());
    });
    unawaited(_start());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!widget.source.available) {
      setState(() => _access = GalleryAccess.denied);
      return;
    }
    final access = await widget.source.requestAccess();
    if (!mounted) return;
    setState(() => _access = access);
    if (access != GalleryAccess.denied) await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    _loading = true;
    try {
      final items = await widget.source.recent(page: _page, size: _perPage);
      if (!mounted) return;
      setState(() {
        _items.addAll(items);
        _page++;
        if (items.length < _perPage) _done = true;
      });
    } on Exception {
      if (mounted) setState(() => _done = true);
    } finally {
      _loading = false;
    }
  }

  void _toggle(GalleryItem item) {
    setState(() {
      if (!_selected.remove(item.id) && _selected.length < widget.maxSelected) _selected.add(item.id);
    });
    if (!_selected.contains(item.id)) return;
    final file = _files[item.id] ??= item.file().catchError((Object _) => null);
    final selected = widget.onSelected;
    if (selected != null) {
      unawaited(
        file.then((value) {
          if (value != null && _selected.contains(item.id)) selected(value);
        }),
      );
    }
  }

  Future<void> _send() async {
    if (_selected.isEmpty || _sending) return;
    setState(() => _sending = true);
    final byId = {for (final item in _items) item.id: item};
    final files = <File>[];
    for (final id in _selected) {
      final file = await (_files[id] ?? byId[id]?.file());
      if (file != null) files.add(file);
    }
    if (!mounted) return;
    Navigator.pop(context, AttachPick.files(files));
  }

  void _choose(AttachmentSource source) => Navigator.pop(context, AttachPick.source(source));

  @override
  Widget build(BuildContext context) {
    final count = _selected.length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: AppColors.ink(0.24), borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: LayoutBuilder(
              builder: (context, constraints) => Wrap(
                key: const ValueKey('attach_sheet_actions'),
                runSpacing: 8,
                children: [
                  for (final action in widget.actions)
                    SizedBox(
                      width: constraints.maxWidth / 4,
                      child: _ActionButton(action: action, onTap: () => _choose(action.source)),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    count == 0
                        ? tx(en: 'Recent', pt: 'Recentes', es: 'Recientes')
                        : tx(en: '$count selected', pt: '$count selecionada${count == 1 ? '' : 's'}', es: '$count seleccionada${count == 1 ? '' : 's'}'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('attach_sheet_folders'),
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(tx(en: 'Folders', pt: 'Pastas', es: 'Carpetas')),
                  onPressed: () => _choose(AttachmentSource.gallery),
                ),
              ],
            ),
          ),
          Expanded(child: _media()),
          if (count > 0)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    key: const ValueKey('attach_sheet_send'),
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send_rounded),
                    label: Text(tx(en: 'Send ($count)', pt: 'Enviar ($count)', es: 'Enviar ($count)')),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _media() {
    final camera = widget.camera;
    if (_access == null) return const Center(child: CircularProgressIndicator());
    if (_access == GalleryAccess.denied) {
      return ListView(
        padding: const EdgeInsets.all(2),
        children: [
          if (camera)
            SizedBox(
              height: 120,
              child: Row(
                children: [
                  Expanded(child: _CameraTile(onTap: () => _choose(AttachmentSource.camera))),
                  const Spacer(flex: 2),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  tx(
                    en: 'Allow photos and videos to see the recent ones here.',
                    pt: 'Libere fotos e vídeos para ver as recentes aqui.',
                    es: 'Permite fotos y videos para ver los recientes aquí.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('attach_sheet_allow'),
                  onPressed: () => unawaited(widget.source.openSettings()),
                  child: Text(tx(en: 'Open settings', pt: 'Abrir configurações', es: 'Abrir ajustes')),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final offset = camera ? 1 : 0;
    return GridView.builder(
      key: const ValueKey('attach_sheet_media'),
      controller: _scroll,
      padding: const EdgeInsets.all(2),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
      itemCount: _items.length + offset,
      itemBuilder: (context, i) {
        if (camera && i == 0) return _CameraTile(onTap: () => _choose(AttachmentSource.camera));
        final item = _items[i - offset];
        final order = _selected.indexOf(item.id);
        return GalleryTile(key: ValueKey('attach_sheet_item_${item.id}'), item: item, order: order < 0 ? null : order + 1, onTap: () => _toggle(item));
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action, required this.onTap});

  final AttachmentAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey('attach_${action.source.name}'),
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          Container(
            width: 56,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.ink(0.14)),
            ),
            child: Icon(action.icon, color: action.color, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            action.label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 11.5, height: 1.15),
          ),
        ],
      ),
    );
  }
}

class _CameraTile extends StatelessWidget {
  const _CameraTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('attach_sheet_camera'),
      color: AppColors.ink(0.06),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.camera_alt_rounded, color: Color(0xFF00E676), size: 32),
            const SizedBox(height: 6),
            Text(
              tx(en: 'Camera', pt: 'Câmera', es: 'Cámara'),
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
