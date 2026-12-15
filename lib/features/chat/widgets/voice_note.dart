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
import '../../settings/providers/appearance_provider.dart';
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
    if (player == null || _duration == Duration.zero || !mounted) return;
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
    final look = AudioLook.of(ref.watch(audioSkinProvider), mine: widget.mine);
    final active = look.active;
    final inactive = look.inactive;
    final levels = widget.attachment.levels;
    final playing = _state == PlayerState.playing;
    final progress = _duration.inMilliseconds > 0 ? _position.inMilliseconds / _duration.inMilliseconds : 0.0;
    final speed = VoiceNote.speeds[_speed];
    return Container(
      key: ValueKey('attachment_${widget.attachment.blobId}'),
      width: 300,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: look.card,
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
                    decoration: look.button,
                    child: Center(
                      child: switch (bytes) {
                        AsyncError() => Icon(Icons.error_outline, color: AppColors.neonRed.withValues(alpha: 0.9), size: 24),
                        _ when ready == null || _preparing => SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: active, backgroundColor: AppColors.ink(0.24)),
                        ),
                        _ => Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: look.icon, size: 26),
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
                      child: SizedBox(
                        height: 30,
                        child: CustomPaint(
                          painter: AudioWavePainter(
                            levels: levels,
                            count: count,
                            barWidth: barWidth,
                            progress: ready != null && (_position > Duration.zero || playing) ? progress : -1,
                            active: active,
                            inactive: inactive,
                            skin: look.skin,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Text(
                ready == null ? formatBytes(widget.attachment.size) : formatClock(_position > Duration.zero ? _position : _duration),
                style: TextStyle(color: look.label, fontSize: 11, fontWeight: FontWeight.bold),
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
                          style: TextStyle(color: look.label, fontSize: 11, fontWeight: FontWeight.bold),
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

class AudioLook {
  const AudioLook({
    required this.skin,
    required this.card,
    required this.button,
    required this.icon,
    required this.active,
    required this.inactive,
    required this.label,
  });

  final AudioSkin skin;
  final BoxDecoration card;
  final BoxDecoration button;
  final Color icon;
  final Color active;
  final Color inactive;
  final Color label;

  static AudioLook of(AudioSkin skin, {required bool mine}) {
    final accent = AppColors.accent;
    final ink = AppColors.textPrimary;
    return switch (skin) {
      AudioSkin.classic => AudioLook(
        skin: skin,
        card: BoxDecoration(color: mine ? const Color(0xFF0D3B43) : const Color(0xFF1F1F1F), borderRadius: BorderRadius.circular(16)),
        button: BoxDecoration(
          color: Colors.white.withValues(alpha: mine ? 0.2 : 0.1),
          shape: BoxShape.circle,
        ),
        icon: mine ? Colors.white : Colors.cyan,
        active: mine ? Colors.white : Colors.cyan,
        inactive: Colors.grey.withValues(alpha: 0.3),
        label: Colors.grey,
      ),
      AudioSkin.neon => AudioLook(
        skin: skin,
        card: BoxDecoration(
          color: const Color(0xFF070B12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withValues(alpha: 0.8), width: 1.2),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.28), blurRadius: 14)],
        ),
        button: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent, width: 2),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.5), blurRadius: 10)],
        ),
        icon: accent,
        active: accent,
        inactive: accent.withValues(alpha: 0.18),
        label: accent.withValues(alpha: 0.8),
      ),
      AudioSkin.dots => AudioLook(
        skin: skin,
        card: BoxDecoration(color: Color.lerp(AppColors.surface, accent, mine ? 0.2 : 0.1), borderRadius: BorderRadius.circular(22)),
        button: BoxDecoration(color: accent, shape: BoxShape.circle),
        icon: AppColors.palette.isLight ? Colors.white : Colors.black,
        active: accent,
        inactive: ink.withValues(alpha: 0.18),
        label: AppColors.textSecondary,
      ),
      AudioSkin.minimal => AudioLook(
        skin: skin,
        card: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ink.withValues(alpha: 0.14)),
        ),
        button: const BoxDecoration(shape: BoxShape.circle),
        icon: ink,
        active: ink,
        inactive: ink.withValues(alpha: 0.16),
        label: AppColors.textSecondary,
      ),
      AudioSkin.gradient => AudioLook(
        skin: skin,
        card: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(colors: [accent, Color.lerp(accent, const Color(0xFF7C3AED), 0.6)!, const Color(0xFFEC4899)]),
        ),
        button: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        icon: Color.lerp(accent, Colors.black, 0.35)!,
        active: Colors.white,
        inactive: Colors.white.withValues(alpha: 0.35),
        label: Colors.white.withValues(alpha: 0.9),
      ),
    };
  }
}

class AudioWavePainter extends CustomPainter {
  AudioWavePainter({
    required this.levels,
    required this.count,
    required this.barWidth,
    required this.progress,
    required this.active,
    required this.inactive,
    required this.skin,
  });

  final List<int> levels;
  final int count;
  final double barWidth;
  final double progress;
  final Color active;
  final Color inactive;
  final AudioSkin skin;

  double _level(int index) => levels.isEmpty ? 0.25 : levels[index] / 255;

  @override
  void paint(Canvas canvas, Size size) {
    if (skin == AudioSkin.minimal) {
      final y = size.height / 2;
      final track = Paint()
        ..color = inactive
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), track);
      final done = progress.clamp(0.0, 1.0) * (size.width - 4) + 2;
      canvas.drawLine(Offset(2, y), Offset(done, y), track..color = active);
      canvas.drawCircle(Offset(done, y), 6, Paint()..color = active);
      return;
    }
    final step = size.width / count;
    for (var index = 0; index < count; index++) {
      final lit = progress >= 0 && index / count <= progress;
      final color = lit ? active : inactive;
      final x = step * index + step / 2;
      final paint = Paint()..color = color;
      if (skin == AudioSkin.dots) {
        final radius = 1.2 + _level(index) * (step * 0.42 - 1.2).clamp(0.6, 3.6).toDouble();
        canvas.drawCircle(Offset(x, size.height / 2), radius.clamp(1.6, size.height / 2).toDouble(), paint);
        continue;
      }
      final double height = 4 + (levels.isEmpty ? 6 : _level(index) * 26);
      final rect = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, size.height / 2), width: barWidth, height: height), const Radius.circular(10));
      if (skin == AudioSkin.neon && lit) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = color.withValues(alpha: 0.6)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(AudioWavePainter old) =>
      old.progress != progress || old.active != active || old.inactive != inactive || old.skin != skin || old.count != count || old.levels != levels;
}

class AudioSkinPreview extends StatelessWidget {
  const AudioSkinPreview({super.key, required this.skin});

  final AudioSkin skin;

  static const _levels = [60, 120, 200, 140, 90, 170, 230, 160, 100, 70, 130, 210, 180, 110, 80, 150, 190, 120, 70, 50];

  @override
  Widget build(BuildContext context) {
    final look = AudioLook.of(skin, mine: false);
    return Container(
      width: 150,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: look.card,
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: look.button,
            child: Icon(Icons.play_arrow_rounded, color: look.icon, size: 18),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 22,
              child: CustomPaint(
                painter: AudioWavePainter(
                  levels: _levels,
                  count: _levels.length,
                  barWidth: 2.4,
                  progress: 0.45,
                  active: look.active,
                  inactive: look.inactive,
                  skin: skin,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
