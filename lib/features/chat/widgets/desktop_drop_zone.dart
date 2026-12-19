import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/files/file_io_stream.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../services/media_service.dart';
import '../services/photo_shrink.dart';
import '../services/video_probe.dart';
import 'attachments.dart';

class DesktopDropZone extends StatefulWidget {
  final Widget child;
  final Future<void> Function(List<PreparedFile> files, String caption) onSend;
  final void Function(List<XFile> files, String caption, MediaQuality quality)? onSendPicked;
  final bool Function()? hd;
  final void Function(XFile file, MediaQuality quality)? onWarm;
  final void Function(Iterable<String> paths, MediaQuality quality)? onKeepWarm;

  const DesktopDropZone({super.key, required this.child, required this.onSend, this.onSendPicked, this.hd, this.onWarm, this.onKeepWarm});

  @override
  State<DesktopDropZone> createState() => _DesktopDropZoneState();
}

class _DesktopDropZoneState extends State<DesktopDropZone> {
  bool _isDragging = false;
  bool _reviewing = false;

  Future<bool> _pasteFiles() async {
    final paths = await Pasteboard.files();
    if (paths.isNotEmpty) {
      await _review([for (final path in paths) XFile(path, name: path.split(RegExp(r'[\\/]')).last)]);
      return true;
    }
    final bytes = await Pasteboard.image;
    if (bytes == null || bytes.isEmpty) return false;
    await _offer([await PreparedFile.prepare(bytes, 'pasted_image.png')]);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {PasteTextIntent: _PasteAction(_pasteFiles)},
      child: DropTarget(
        onDragEntered: (_) => setState(() => _isDragging = true),
        onDragExited: (_) => setState(() => _isDragging = false),
        onDragDone: (details) {
          setState(() => _isDragging = false);
          if (details.files.isNotEmpty) _review(details.files);
        },
        child: Stack(
          children: [
            widget.child,
            if (_isDragging)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.4),
                  child: Center(child: Icon(Icons.file_download_outlined, size: 48, color: AppColors.textPrimary)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(List<XFile> files) async {
    final picked = widget.onSendPicked;
    if (picked != null) {
      final hd = widget.hd?.call() ?? false;
      for (final file in files) {
        widget.onWarm?.call(file, hd ? MediaQuality.original : MediaQuality.compact);
      }
      final sources = <PreparedFile, XFile>{};
      for (final file in files) {
        final mime = PreparedFile.mimeOf(file.name);
        final image = mime.startsWith('image/');
        final placeholder = PreparedFile(
          bytes: image ? await file.readAsBytes() : Uint8List(0),
          name: file.name,
          mime: mime,
          kind: image ? AttachmentKind.image : AttachmentKind.file,
          fileLength: await file.length(),
        );
        sources[placeholder] = file;
      }
      final result = await _ask(sources.keys.toList(), hd: hd);
      final quality = result != null && result.$3 ? MediaQuality.original : MediaQuality.compact;
      final chosen = result == null ? <XFile>[] : [for (final file in result.$1) sources[file]!];
      widget.onKeepWarm?.call([for (final file in chosen) file.path], quality);
      if (result == null) return;
      picked(chosen, result.$2, quality);
      return;
    }
    final prepared = <PreparedFile>[];
    for (final file in files) {
      final candidate = file.path.isNotEmpty && supportsDiskStreaming
          ? await PreparedFile.preparePath(file.path, file.name)
          : await PreparedFile.prepare(await file.readAsBytes(), file.name);
      final details = candidate.isVideo && file.path.isNotEmpty ? await const VideoProbe().probe(file.path) : null;
      prepared.add(details == null ? candidate : candidate.withVideo(details));
    }
    await _offer(prepared);
  }

  Future<(List<PreparedFile>, String, bool)?> _ask(List<PreparedFile> files, {bool? hd}) async {
    if (files.isEmpty || _reviewing || !mounted) return null;
    _reviewing = true;
    try {
      final result = await showDialog<(List<PreparedFile>, String, bool)>(
        context: context,
        builder: (_) => _SendPreview(files: files, hd: hd),
      );
      return result == null || result.$1.isEmpty ? null : result;
    } finally {
      _reviewing = false;
    }
  }

  Future<void> _offer(List<PreparedFile> files) async {
    final result = await _ask(files);
    if (result != null) await widget.onSend(result.$1, result.$2);
  }
}

class _PasteAction extends ContextAction<PasteTextIntent> {
  _PasteAction(this._pasteFiles);

  final Future<bool> Function() _pasteFiles;

  @override
  Object? invoke(PasteTextIntent intent, [BuildContext? context]) async {
    final fallback = callingAction;
    if (await _pasteFiles()) return null;
    if (fallback != null && fallback.isEnabled(intent)) fallback.invoke(intent);
    return null;
  }
}

class _SendPreview extends StatefulWidget {
  const _SendPreview({required this.files, this.hd});

  final List<PreparedFile> files;
  final bool? hd;

  @override
  State<_SendPreview> createState() => _SendPreviewState();
}

class _SendPreviewState extends State<_SendPreview> {
  late final List<PreparedFile> _files = [...widget.files];
  late bool _hd = widget.hd ?? false;
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _send() => Navigator.pop(context, (_files, _caption.text.trim(), _hd));

  @override
  Widget build(BuildContext context) {
    final count = _files.length;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.neonCyan.withValues(alpha: 0.4)),
      ),
      title: Text(
        count == 1
            ? tx(en: 'Send 1 file', pt: 'Enviar 1 arquivo', es: 'Enviar 1 archivo')
            : tx(en: 'Send $count files', pt: 'Enviar $count arquivos', es: 'Enviar $count archivos'),
        style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (index, file) in _files.indexed)
                      _FileTile(
                        key: ValueKey('send_preview_file_$index'),
                        file: file,
                        large: count == 1,
                        onRemove: () {
                          setState(() => _files.removeAt(index));
                          if (_files.isEmpty) Navigator.pop(context);
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (widget.hd != null && _files.any((file) => file.mime.startsWith('image/') || file.isVideo))
              SwitchListTile(
                key: const ValueKey('send_preview_hd'),
                contentPadding: EdgeInsets.zero,
                value: _hd,
                onChanged: (value) => setState(() => _hd = value),
                title: Text(
                  tx(en: 'Send in HD (no quality loss)', pt: 'Enviar em HD (sem perda)', es: 'Enviar en HD (sin pérdida)'),
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                ),
                subtitle: Text(
                  tx(
                    en: 'Off: smaller files that arrive almost instantly.',
                    pt: 'Desligado: arquivos menores, que chegam quase na hora.',
                    es: 'Desactivado: archivos más pequeños que llegan casi al instante.',
                  ),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('send_preview_caption'),
              controller: _caption,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: tx(en: 'Add a message (optional)', pt: 'Adicionar uma mensagem (opcional)', es: 'Añadir un mensaje (opcional)'),
                filled: true,
                fillColor: AppColors.background,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        FilledButton.icon(
          key: const ValueKey('send_preview_send'),
          onPressed: _send,
          icon: const Icon(Icons.send_rounded, size: 18),
          label: Text(tx(en: 'Send', pt: 'Enviar', es: 'Enviar')),
        ),
      ],
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({super.key, required this.file, required this.large, required this.onRemove});

  final PreparedFile file;
  final bool large;
  final VoidCallback onRemove;

  Uint8List? get _image {
    if (file.kind == AttachmentKind.image && file.bytes.isNotEmpty) return file.bytes;
    if (file.preview.isEmpty) return null;
    try {
      return base64Decode(file.preview);
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final width = large ? 460.0 : 140.0;
    final height = large ? 240.0 : 110.0;
    return Stack(
      children: [
        Container(
          width: width,
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: image != null
              ? Image.memory(image, fit: large ? BoxFit.contain : BoxFit.cover, gaplessPlayback: true)
              : Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(file.isVideo ? Icons.movie_outlined : Icons.insert_drive_file_outlined, color: AppColors.neonCyan, size: large ? 48 : 32),
                      const SizedBox(height: 8),
                      Text(
                        file.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textPrimary, fontSize: 12),
                      ),
                      Text(formatBytes(file.length), style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
        ),
        Positioned(
          right: 4,
          top: 4,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: onRemove,
              icon: Icon(Icons.close_rounded, color: AppColors.textPrimary),
            ),
          ),
        ),
      ],
    );
  }
}
