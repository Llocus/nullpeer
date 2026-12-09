import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../../core/files/file_io_stream.dart';
import '../services/media_service.dart';
import '../services/video_probe.dart';

class DesktopDropZone extends StatefulWidget {
  final Widget child;
  final Future<void> Function(List<PreparedFile> files) onFilesDropped;
  final Future<void> Function(Uint8List bytes)? onImagePasted;

  const DesktopDropZone({super.key, required this.child, required this.onFilesDropped, this.onImagePasted});

  @override
  State<DesktopDropZone> createState() => _DesktopDropZoneState();
}

class _DesktopDropZoneState extends State<DesktopDropZone> {
  bool _isDragging = false;

  Future<void> _handlePaste() async {
    final bytes = await Pasteboard.image;
    if (bytes != null && bytes.isNotEmpty && widget.onImagePasted != null) {
      await widget.onImagePasted!(bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): _handlePaste,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): _handlePaste,
      },
      child: Focus(
        autofocus: false,
        child: DropTarget(
          onDragEntered: (_) => setState(() => _isDragging = true),
          onDragExited: (_) => setState(() => _isDragging = false),
          onDragDone: (details) {
            setState(() => _isDragging = false);
            if (details.files.isNotEmpty) {
              _processFiles(details.files);
            }
          },
          child: Stack(
            children: [
              widget.child,
              if (_isDragging)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.4),
                    child: Center(child: Icon(Icons.file_download_outlined, size: 48, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _processFiles(List<XFile> files) async {
    final prepared = <PreparedFile>[];
    for (final file in files) {
      final candidate = file.path.isNotEmpty && supportsDiskStreaming
          ? await PreparedFile.preparePath(file.path, file.name)
          : await PreparedFile.prepare(await file.readAsBytes(), file.name);
      final details = candidate.isVideo && file.path.isNotEmpty ? await const VideoProbe().probe(file.path) : null;
      prepared.add(details == null ? candidate : candidate.withVideo(details));
    }
    if (prepared.isNotEmpty) {
      await widget.onFilesDropped(prepared);
    }
  }
}
