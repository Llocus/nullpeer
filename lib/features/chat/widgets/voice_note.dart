import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/temporary_file.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../models/attachment.dart';
import '../providers/chat_providers.dart';
import '../../calls/providers/media_settings_provider.dart';
import '../../transcription/widgets/transcript_panel.dart';
import 'attachments.dart';

String formatClock(Duration duration) {
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return duration.inHours > 0 ? '${duration.inHours}:$minutes:$seconds' : '$minutes:$seconds';
}

final _activeVoiceNote = ValueNotifier<String?>(null);

class VoiceNote extends ConsumerStatefulWidget {
  const VoiceNote({super.key, required this.attachment, required this.mine});

  final Attachment attachment;
  final bool mine;

  static const speeds = [1.0, 1.5, 2.0];

  @override
  ConsumerState<VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends ConsumerState<VoiceNote> {
  AudioPlayer? _player;
  String? _source;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Duration _position = Duration.zero;
  late Duration _duration = Duration(milliseconds: widget.attachment.durationMs);
  PlayerState _state = PlayerState.stopped;
  int _speed = 0;
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    _activeVoiceNote.addListener(_onActiveChanged);
  }

  void _onActiveChanged() {
    if (_activeVoiceNote.value != widget.attachment.blobId && _state == PlayerState.playing) _player?.pause();
  }

  @override
  void dispose() {
    _activeVoiceNote.removeListener(_onActiveChanged);
    if (_activeVoiceNote.value == widget.attachment.blobId) _activeVoiceNote.value = null;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player?.dispose();
    final source = _source;
    if (source != null) unawaited(deleteTemporary(source));
    super.dispose();
  }

  Future<AudioPlayer?> _prepare(Uint8List bytes) async {
    final existing = _player;
    if (existing != null) return existing;
    setState(() => _preparing = true);
    try {
      final player = AudioPlayer();
      final source = await writeTemporary('voice-${widget.attachment.blobId}.wav', bytes);
      _source = source;
      await player.setSource(kIsWeb ? UrlSource(source) : DeviceFileSource(source));
      await player.setReleaseMode(ReleaseMode.stop);
      final defaultVolume = ref.read(mediaSettingsProvider).defaultMediaVolume;
      await player.setVolume(defaultVolume);
      _subscriptions
        ..add(player.onPositionChanged.listen((position) => mounted ? setState(() => _position = position) : null))
        ..add(player.onDurationChanged.listen((duration) => mounted && duration > Duration.zero ? setState(() => _duration = duration) : null))
        ..add(player.onPlayerStateChanged.listen((state) => mounted ? setState(() => _state = state) : null))
        ..add(
          player.onPlayerComplete.listen((_) {
            if (mounted) setState(() => _position = Duration.zero);
          }),
        );
      if (!mounted) {
        await player.dispose();
        return null;
      }
      _player = player;
      return player;
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _toggle(Uint8List bytes) async {
    try {
      final player = await _prepare(bytes);
      if (player == null) return;
      if (_state == PlayerState.playing) {
        await player.pause();
        return;
      }
      _activeVoiceNote.value = widget.attachment.blobId;
      await player.setPlaybackRate(VoiceNote.speeds[_speed]);
      await player.resume();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tx(en: 'This audio could not be played.', pt: 'Não foi possível tocar este áudio.', es: 'No se pudo reproducir este audio.')),
            backgroundColor: AppColors.neonRed,
          ),
        );
      }
    }
  }

  Future<void> _seek(double fraction, Uint8List bytes) async {
    final player = await _prepare(bytes);
    if (player == null || _duration == Duration.zero) return;
    final target = _duration * fraction.clamp(0.0, 1.0);
    setState(() => _position = target);
    await player.seek(target);
  }

  Future<void> _cycleSpeed() async {
    setState(() => _speed = (_speed + 1) % VoiceNote.speeds.length);
    await _player?.setPlaybackRate(VoiceNote.speeds[_speed]);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = ref.watch(attachmentBytesProvider(BlobRequest(widget.attachment, BlobHolders.of(context))));
    final ready = bytes.value;
    final active = widget.mine ? Colors.white : Colors.cyan;
    final inactive = Colors.grey.withValues(alpha: 0.3);
    final levels = widget.attachment.levels;
    final playing = _state == PlayerState.playing;
    final progress = _duration.inMilliseconds > 0 ? _position.inMilliseconds / _duration.inMilliseconds : 0.0;
    final speed = VoiceNote.speeds[_speed];
    return Container(
      key: ValueKey('attachment_${widget.attachment.blobId}'),
      width: 300,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: widget.mine ? const Color(0xFF0D3B43) : const Color(0xFF1F1F1F), borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Semantics(
                button: true,
                label: tx(en: 'Play or pause', pt: 'Reproduzir ou pausar', es: 'Reproducir o pausar'),
                child: GestureDetector(
                  key: ValueKey('voice_toggle_${widget.attachment.blobId}'),
                  onTap: ready == null ? null : () => _toggle(ready),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: widget.mine ? 0.2 : 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: switch (bytes) {
                        AsyncError() => Icon(Icons.error_outline, color: AppColors.neonRed.withValues(alpha: 0.9), size: 24),
                        _ when ready == null || _preparing => SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: active, backgroundColor: Colors.white24),
                        ),
                        _ => Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: active, size: 26),
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    void seekAt(Offset position) {
                      if (ready != null) _seek(position.dx / constraints.maxWidth, ready);
                    }

                    final count = levels.isEmpty ? 32 : levels.length;
                    final barWidth = ((constraints.maxWidth / count) - 1.5).clamp(1.5, 4.0);
                    return GestureDetector(
                      onTapDown: (details) => seekAt(details.localPosition),
                      onHorizontalDragUpdate: (details) => seekAt(details.localPosition),
                      child: Container(
                        height: 30,
                        color: Colors.transparent,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (var index = 0; index < count; index++)
                              Container(
                                width: barWidth,
                                height: 4 + (levels.isEmpty ? 6 : levels[index] / 255 * 26),
                                decoration: BoxDecoration(
                                  color: ready != null && index / count <= progress && (_position > Duration.zero || playing) ? active : inactive,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Text(
                ready == null ? formatBytes(widget.attachment.size) : formatClock(_position > Duration.zero ? _position : _duration),
                style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              if (ready != null) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: tx(en: 'Playback speed', pt: 'Velocidade de reprodução', es: 'Velocidad de reproducción'),
                  child: InkWell(
                    key: ValueKey('voice_speed_${widget.attachment.blobId}'),
                    onTap: _cycleSpeed,
                    borderRadius: BorderRadius.circular(16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      child: Center(
                        child: Text(
                          '${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
                          style: const TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          TranscriptPanel(attachment: widget.attachment, bytes: ready, mine: widget.mine),
        ],
      ),
    );
  }
}
