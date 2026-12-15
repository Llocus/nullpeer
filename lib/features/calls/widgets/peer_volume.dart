import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../services/peer_volumes.dart';

Future<void> showPeerVolume(BuildContext context, {required PeerVolumes volumes, required String userId, required String name, required bool streaming}) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('peer_volume_dialog'),
        backgroundColor: AppColors.surface,
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VolumeSlider(
                key: const ValueKey('peer_voice_volume'),
                label: tx(en: 'Voice volume', pt: 'Volume da voz', es: 'Volumen de la voz'),
                icon: Icons.mic_rounded,
                volumes: volumes,
                userId: userId,
                stream: false,
              ),
              if (streaming) ...[
                const SizedBox(height: 12),
                VolumeSlider(
                  key: const ValueKey('peer_stream_volume'),
                  label: tx(en: 'Stream volume', pt: 'Volume da transmissão', es: 'Volumen de la transmisión'),
                  icon: Icons.screen_share_rounded,
                  volumes: volumes,
                  userId: userId,
                  stream: true,
                ),
              ],
              const SizedBox(height: 8),
              Text(
                tx(
                  en: 'Saved for this person in every call.',
                  pt: 'Fica salvo para essa pessoa em todas as ligações.',
                  es: 'Se guarda para esta persona en todas las llamadas.',
                ),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tx(en: 'Done', pt: 'Pronto', es: 'Listo')),
          ),
        ],
      ),
    );

class VolumeSlider extends StatefulWidget {
  const VolumeSlider({
    super.key,
    required this.label,
    required this.icon,
    required this.volumes,
    required this.userId,
    required this.stream,
    this.compact = false,
  });

  final String label;
  final IconData icon;
  final PeerVolumes volumes;
  final String userId;
  final bool stream;
  final bool compact;

  @override
  State<VolumeSlider> createState() => _VolumeSliderState();
}

class _VolumeSliderState extends State<VolumeSlider> {
  late double _value = _read();
  StreamSubscription<String>? _changes;

  double _read() => widget.stream ? widget.volumes.stream(widget.userId) : widget.volumes.voice(widget.userId);

  @override
  void initState() {
    super.initState();
    _changes = widget.volumes.changes.listen((user) {
      if (user == widget.userId && mounted) setState(() => _value = _read());
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  void _set(double value) {
    setState(() => _value = value);
    if (widget.stream) {
      widget.volumes.setStream(widget.userId, value);
    } else {
      widget.volumes.setVoice(widget.userId, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final percent = '${(_value * 100).round()}%';
    final slider = Slider(
      value: _value,
      max: PeerVolumes.max,
      divisions: 40,
      label: percent,
      activeColor: _value > 1.0 ? AppColors.neonRed : AppColors.neonCyan,
      semanticFormatterCallback: (_) => '${widget.label} $percent',
      onChanged: _set,
    );
    if (widget.compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: _value == 0 ? tx(en: 'Unmute', pt: 'Ativar som', es: 'Activar sonido') : tx(en: 'Mute', pt: 'Silenciar', es: 'Silenciar'),
            icon: Icon(_value == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
            onPressed: () => _set(_value == 0 ? 1.0 : 0.0),
          ),
          SizedBox(width: 160, child: slider),
          SizedBox(
            width: 44,
            child: Text(percent, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.icon, size: 18, color: AppColors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(widget.label, style: TextStyle(color: AppColors.textPrimary, fontSize: 14)),
            ),
            Text(percent, style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
          ],
        ),
        slider,
      ],
    );
  }
}
