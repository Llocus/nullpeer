import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../../core/video/video_frames.dart';
import '../services/video_sticker.dart';

Future<bool> videoStickersAvailable() => videoFramesAvailable();

Future<Uint8List?> showVideoStickerDialog(BuildContext context) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'videos',
        extensions: ['mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi', '3gp'],
        mimeTypes: ['video/*'],
        uniformTypeIdentifiers: ['public.movie'],
      ),
    ],
  );
  if (file == null || file.path.isEmpty || !context.mounted) return null;
  final duration = await videoDurationMs(file.path);
  if (!context.mounted) return null;
  if (duration == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tx(en: 'This video could not be read.', pt: 'Não foi possível ler este vídeo.', es: 'No se pudo leer este video.')),
        backgroundColor: AppColors.neonRed,
      ),
    );
    return null;
  }
  return showDialog<Uint8List>(
    context: context,
    builder: (_) => VideoStickerDialog(path: file.path, durationMs: duration),
  );
}

class VideoStickerDialog extends StatefulWidget {
  const VideoStickerDialog({super.key, required this.path, required this.durationMs});

  final String path;
  final int durationMs;

  @override
  State<VideoStickerDialog> createState() => _VideoStickerDialogState();
}

class _VideoStickerDialogState extends State<VideoStickerDialog> {
  late int _length = widget.durationMs.clamp(500, VideoSticker.maxLengthMs);
  int _start = 0;
  Uint8List? _frame;
  Uint8List? _result;
  bool _busy = false;
  bool _failed = false;
  int _preview = 0;

  int get _maxStart => (widget.durationMs - _length).clamp(0, widget.durationMs);

  @override
  void initState() {
    super.initState();
    unawaited(_loadFrame());
  }

  Future<void> _loadFrame() async {
    final ticket = ++_preview;
    final frames = await videoFrames(widget.path, startMs: _start, lengthMs: 100, fps: 10, side: VideoSticker.side);
    if (!mounted || ticket != _preview) return;
    setState(() => _frame = frames.isEmpty ? null : frames.first);
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final frames = await videoFrames(widget.path, startMs: _start, lengthMs: _length, fps: VideoSticker.fps, side: VideoSticker.side);
    final encoded = frames.isEmpty ? null : await VideoSticker.encode(frames);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = encoded;
      _failed = encoded == null;
    });
  }

  String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)}s';

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return AlertDialog(
      key: const ValueKey('video_sticker_dialog'),
      backgroundColor: AppColors.surface,
      title: Text(tx(en: 'Sticker from a video', pt: 'Figurinha de um vídeo', es: 'Sticker de un video')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(color: AppColors.ink(0.05), borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: _busy
                    ? CircularProgressIndicator(color: AppColors.neonCyan)
                    : result != null
                    ? Image.memory(result, key: const ValueKey('video_sticker_result'), fit: BoxFit.contain, gaplessPlayback: true)
                    : _frame != null
                    ? Image.memory(_frame!, fit: BoxFit.contain, gaplessPlayback: true)
                    : Icon(Icons.movie_outlined, size: 48, color: AppColors.ink(0.3)),
              ),
            ),
            if (_failed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tx(
                    en: 'Could not make a sticker from this part. Try a shorter one.',
                    pt: 'Não deu para criar a figurinha desse trecho. Tente um mais curto.',
                    es: 'No se pudo crear el sticker de esta parte. Prueba una más corta.',
                  ),
                  style: TextStyle(color: AppColors.neonRed, fontSize: 12),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${tx(en: 'Start', pt: 'Início', es: 'Inicio')}: ${_seconds(_start)}',
              style: const TextStyle(fontSize: 13),
            ),
            Slider(
              key: const ValueKey('video_sticker_start'),
              value: _start.toDouble(),
              max: _maxStart.toDouble() <= 0 ? 1 : _maxStart.toDouble(),
              onChanged: _busy || _maxStart <= 0
                  ? null
                  : (value) => setState(() {
                      _start = value.round();
                      _result = null;
                    }),
              onChangeEnd: (_) => unawaited(_loadFrame()),
            ),
            Text(
              '${tx(en: 'Length', pt: 'Duração', es: 'Duración')}: ${_seconds(_length)}',
              style: const TextStyle(fontSize: 13),
            ),
            Slider(
              key: const ValueKey('video_sticker_length'),
              value: _length.toDouble(),
              min: 500,
              max: widget.durationMs.clamp(501, VideoSticker.maxLengthMs).toDouble(),
              onChanged: _busy || widget.durationMs <= 500
                  ? null
                  : (value) => setState(() {
                      _length = value.round();
                      _start = _start.clamp(0, _maxStart);
                      _result = null;
                    }),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        if (result == null)
          FilledButton(
            key: const ValueKey('video_sticker_generate'),
            onPressed: _busy ? null : _generate,
            child: Text(tx(en: 'Preview', pt: 'Pré-visualizar', es: 'Vista previa')),
          )
        else
          FilledButton(
            key: const ValueKey('video_sticker_save'),
            onPressed: () => Navigator.pop(context, result),
            child: Text(tx(en: 'Use as sticker', pt: 'Usar como figurinha', es: 'Usar como sticker')),
          ),
      ],
    );
  }
}
