import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../chat/models/attachment.dart';
import '../providers/transcription_providers.dart';

class TranscriptPanel extends ConsumerStatefulWidget {
  const TranscriptPanel({super.key, required this.attachment, required this.bytes, required this.mine});

  final Attachment attachment;
  final Uint8List? bytes;
  final bool mine;

  @override
  ConsumerState<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends ConsumerState<TranscriptPanel> {
  bool _open = false;
  bool _working = false;
  String _error = '';

  Future<void> _transcribe(Uint8List bytes) async {
    setState(() {
      _working = true;
      _error = '';
    });
    try {
      final text = await ref.read(transcriptionProvider.notifier).transcribe(bytes);
      await ref
          .read(transcriptsProvider.notifier)
          .save(widget.attachment.blobId, text.isEmpty ? tx(en: '(no speech detected)', pt: '(nenhuma fala detectada)', es: '(no se detectó voz)') : text);
      if (mounted) setState(() => _open = true);
    } on TranscriptionException {
      if (mounted) {
        setState(
          () => _error = tx(en: 'Could not transcribe this audio.', pt: 'Não foi possível transcrever este áudio.', es: 'No se pudo transcribir este audio.'),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _copy() async {
    final text = widget.attachment.transcript.isNotEmpty
        ? widget.attachment.transcript
        : ref.read(transcriptsProvider.select((items) => items[widget.attachment.blobId])) ?? '';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tx(en: 'Transcript copied!', pt: 'Transcrição copiada!', es: '¡Transcripción copiada!')),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = ref.watch(transcriptsProvider.select((items) => items[widget.attachment.blobId]));
    ref.watch(transcriptionProvider);
    final text = widget.attachment.transcript.isNotEmpty ? widget.attachment.transcript : local ?? '';
    final color = widget.mine ? AppColors.ink(0.7) : AppColors.textMuted;

    if (text.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: ValueKey('transcricao_abrir_${widget.attachment.blobId}'),
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.subtitles_outlined, size: 14, color: AppColors.ink(0.54)),
                      const SizedBox(width: 5),
                      Text(
                        tx(en: 'Transcript', pt: 'Transcrição', es: 'Transcripción'),
                        style: TextStyle(color: AppColors.ink(0.54), fontSize: 11.5),
                      ),
                      Icon(_open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 16, color: AppColors.ink(0.54)),
                    ],
                  ),
                ),
              ),
              if (_open) ...[
                const SizedBox(width: 4),
                IconButton(
                  key: ValueKey('transcricao_copiar_${widget.attachment.blobId}'),
                  tooltip: tx(en: 'Copy text', pt: 'Copiar texto', es: 'Copiar texto'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  splashRadius: 14,
                  icon: Icon(Icons.copy_rounded, size: 14, color: AppColors.ink(0.54)),
                  onPressed: _copy,
                ),
              ],
            ],
          ),
          if (_open) ...[
            SelectableText(
              text,
              key: ValueKey('transcricao_texto_${widget.attachment.blobId}'),
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13, height: 1.3, fontStyle: FontStyle.italic),
            ),
          ],
        ],
      );
    }

    final bytes = widget.bytes;
    if (bytes == null || !ref.read(transcriptionProvider.notifier).ready) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          TextButton.icon(
            key: ValueKey('transcricao_transcrever_${widget.attachment.blobId}'),
            style: TextButton.styleFrom(foregroundColor: color, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
            onPressed: _working ? null : () => _transcribe(bytes),
            icon: _working
                ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: color))
                : const Icon(Icons.subject_rounded, size: 16),
            label: Text(
              _working ? tx(en: 'Transcribing…', pt: 'Transcrevendo…', es: 'Transcribiendo…') : tx(en: 'Transcribe', pt: 'Transcrever', es: 'Transcribir'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (_error.isNotEmpty)
            Expanded(
              child: Text(_error, style: const TextStyle(color: AppColors.neonRed, fontSize: 11)),
            ),
        ],
      ),
    );
  }
}
