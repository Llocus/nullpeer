import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/files/soundboard_folder.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../providers/soundboard_providers.dart';
import '../services/soundboard_service.dart';

XTypeGroup get _soundTypes => XTypeGroup(
  label: tx(en: 'Audio', pt: 'Áudios', es: 'Audios'),
  extensions: ['mp3', 'wav', 'ogg', 'oga', 'm4a', 'aac', 'flac', 'opus'],
  mimeTypes: ['audio/*'],
  uniformTypeIdentifiers: ['public.audio'],
);

Future<void> showSoundboard(BuildContext context, {required bool deafened}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.dialogBackground,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 560),
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
  builder: (context) => SoundboardPanel(deafened: deafened),
);

class SoundboardButton extends StatelessWidget {
  const SoundboardButton({super.key, required this.size, required this.deafened, required this.enabled});

  final double size;
  final bool deafened;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tx(en: 'Soundboard', pt: 'Painel de sons', es: 'Panel de sonidos'),
    child: Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: const Color(0xFF2B2F36),
        shape: const CircleBorder(),
        child: InkWell(
          key: const ValueKey('call_soundboard'),
          customBorder: const CircleBorder(),
          onTap: enabled ? () => showSoundboard(context, deafened: deafened) : null,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(Icons.library_music_rounded, size: size * 0.46, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

class SoundboardPanel extends ConsumerStatefulWidget {
  const SoundboardPanel({super.key, required this.deafened});

  final bool deafened;

  @override
  ConsumerState<SoundboardPanel> createState() => _SoundboardPanelState();
}

class _SoundboardPanelState extends ConsumerState<SoundboardPanel> {
  String? _playing;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _play(SoundboardSound sound) async {
    final now = DateTime.now();
    if (now.difference(_last) < const Duration(milliseconds: 700)) return;
    _last = now;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _playing = sound.id);
    final bytes = await sound.load();
    if (bytes == null || bytes.length > SoundboardService.maxBytes) {
      if (mounted) setState(() => _playing = null);
      messenger?.showSnackBar(SnackBar(content: Text(_tooLarge()), backgroundColor: AppColors.neonRed));
      return;
    }
    if (!widget.deafened) unawaited(ref.read(soundboardPlayerProvider).play(bytes, ref.read(soundboardVolumeProvider)));
    await ref.read(soundboardServiceProvider)?.play(bytes, sound.label);
    Timer(const Duration(milliseconds: 600), () {
      if (mounted && _playing == sound.id) setState(() => _playing = null);
    });
  }

  static String _tooLarge() => tx(en: 'Sounds must be up to 1 MB.', pt: 'Os sons precisam ter até 1 MB.', es: 'Los sonidos deben tener hasta 1 MB.');

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final files = await openFiles(acceptedTypeGroups: [_soundTypes]);
    var added = 0;
    for (final file in files.take(20)) {
      if (await file.length() > SoundboardService.maxBytes) {
        messenger?.showSnackBar(SnackBar(content: Text('${file.name}: ${_tooLarge()}'), backgroundColor: AppColors.neonRed));
        continue;
      }
      if (await addSoundboardFile(file.name, await file.readAsBytes()) != null) added++;
    }
    if (added > 0) ref.invalidate(soundboardSoundsProvider);
  }

  Future<void> _remove(SoundboardSound sound) async {
    final path = sound.path;
    if (path == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.dialogBackground,
        title: Text(
          tx(en: 'Remove sound?', pt: 'Remover som?', es: '¿Quitar sonido?'),
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: Text(sound.label, style: TextStyle(color: AppColors.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
          ),
          TextButton(
            key: const ValueKey('soundboard_remove_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              tx(en: 'Remove', pt: 'Remover', es: 'Quitar'),
              style: TextStyle(color: AppColors.neonRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await deleteSoundboardFile(path);
    ref.invalidate(soundboardSoundsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final sounds = ref.watch(soundboardSoundsProvider);
    final volume = ref.watch(soundboardVolumeProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          key: const ValueKey('soundboard_panel'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.library_music_rounded, color: AppColors.neonCyan),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tx(en: 'Soundboard', pt: 'Painel de sons', es: 'Panel de sonidos'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                if (soundboardFolderAvailable)
                  IconButton(
                    key: const ValueKey('soundboard_add'),
                    tooltip: tx(en: 'Add sounds', pt: 'Adicionar sons', es: 'Añadir sonidos'),
                    onPressed: _add,
                    icon: Icon(Icons.add_rounded, color: AppColors.textSecondary),
                  ),
                if (soundboardFolderAvailable)
                  IconButton(
                    key: const ValueKey('soundboard_folder'),
                    tooltip: tx(en: 'Open sounds folder', pt: 'Abrir pasta de sons', es: 'Abrir carpeta de sonidos'),
                    onPressed: () async {
                      if (!await openSoundboardFolder()) await _add();
                    },
                    icon: Icon(Icons.folder_open_rounded, color: AppColors.textSecondary),
                  ),
                IconButton(
                  tooltip: tx(en: 'Refresh', pt: 'Atualizar', es: 'Actualizar'),
                  onPressed: () => ref.invalidate(soundboardSoundsProvider),
                  icon: Icon(Icons.refresh_rounded, color: AppColors.textSecondary),
                ),
              ],
            ),
            Text(
              tx(
                en: 'Everyone in the call hears the sound. Put your own audio files (up to 1 MB) in the sounds folder.',
                pt: 'Todos na chamada ouvem o som. Coloque seus próprios áudios (até 1 MB) na pasta de sons.',
                es: 'Todos en la llamada oyen el sonido. Pon tus propios audios (hasta 1 MB) en la carpeta de sonidos.',
              ),
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
              child: sounds.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (list) => SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sound in list)
                        _SoundTile(
                          sound: sound,
                          playing: _playing == sound.id,
                          onTap: () => _play(sound),
                          onRemove: sound.custom ? () => _remove(sound) : null,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: AppColors.textMuted, size: 20),
                Expanded(
                  child: Slider(
                    key: const ValueKey('soundboard_volume'),
                    value: volume,
                    onChanged: (value) => unawaited(ref.read(soundboardVolumeProvider.notifier).set(value)),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text('${(volume * 100).round()}%', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SoundTile extends StatelessWidget {
  const _SoundTile({required this.sound, required this.playing, required this.onTap, this.onRemove});

  final SoundboardSound sound;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTap: onRemove,
    onLongPress: onRemove,
    child: Material(
      color: playing ? AppColors.neonCyan.withValues(alpha: 0.22) : AppColors.ink(0.06),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('soundboard_${sound.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 120,
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: playing ? AppColors.neonCyan : AppColors.ink(0.1)),
          ),
          child: Row(
            children: [
              Icon(sound.custom ? Icons.audio_file_rounded : Icons.music_note_rounded, size: 18, color: AppColors.neonCyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sound.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
