import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../calls/models/media_settings.dart';
import '../../calls/providers/media_settings_provider.dart';
import '../../calls/services/microphone_test.dart';
import '../../calls/services/noise_reduction.dart';
import '../../chat/services/voice_recorder.dart';

typedef MicrophoneList = Future<List<({String id, String label})>> Function();

final microphoneListProvider = Provider<MicrophoneList>(
  (ref) => () async {
    try {
      final devices = await navigator.mediaDevices.enumerateDevices();
      return [
        for (final device in devices)
          if (device.kind == 'audioinput' && device.deviceId.isNotEmpty && device.deviceId != 'default') (id: device.deviceId, label: device.label),
      ];
    } on Object {
      return const <({String id, String label})>[];
    }
  },
);

final speakerListProvider = Provider<MicrophoneList>(
  (ref) => () async {
    try {
      final devices = await navigator.mediaDevices.enumerateDevices();
      return [
        for (final device in devices)
          if (device.kind == 'audiooutput' && device.deviceId.isNotEmpty && device.deviceId != 'default') (id: device.deviceId, label: device.label),
      ];
    } on Object {
      return const <({String id, String label})>[];
    }
  },
);

final microphoneTestFactoryProvider = Provider<MicrophoneTest Function()>((ref) => MicrophoneTest.new);
final testSoundPlayerProvider = Provider<AudioPlayer Function()>((ref) => AudioPlayer.new);

class AudioVideoSection extends ConsumerWidget {
  const AudioVideoSection({super.key});

  static String noiseLabel(NoiseLevel level) => switch (level) {
    NoiseLevel.off => tx(en: 'Off', pt: 'Desligado', es: 'Apagado'),
    NoiseLevel.standard => tx(en: 'Standard', pt: 'Padrão', es: 'Estándar'),
    NoiseLevel.strong => tx(en: 'Strong', pt: 'Forte', es: 'Fuerte'),
    NoiseLevel.maximum => tx(en: 'Maximum', pt: 'Máximo', es: 'Máximo'),
  };

  static String noiseHint(NoiseLevel level) => switch (level) {
    NoiseLevel.off => tx(
      en: 'No noise removal: your voice goes out as the microphone captures it.',
      pt: 'Sem remoção de ruído: sua voz sai como o microfone captura.',
      es: 'Sin eliminación de ruido: tu voz sale como la capta el micrófono.',
    ),
    NoiseLevel.standard when noiseReductionSupported => tx(
      en: 'Normal noise removal: good for fans and traffic. For keyboards and clicks, use Strong.',
      pt: 'A remoção de ruído normal: boa para ventilador e trânsito. Para teclado e cliques, use o Forte.',
      es: 'La eliminación de ruido normal: buena para ventilador y tráfico. Para teclado y clics, usa Fuerte.',
    ),
    NoiseLevel.standard => tx(
      en: 'Normal noise removal: good for fans and traffic.',
      pt: 'A remoção de ruído normal: boa para ventilador e trânsito.',
      es: 'La eliminación de ruido normal: buena para ventilador y tráfico.',
    ),
    NoiseLevel.strong when noiseReductionSupported => tx(
      en: 'Removes keyboard, mouse clicks, fans and other background noise with an AI filter (RNNoise) that runs on your computer.',
      pt: 'Remove teclado, cliques do mouse, ventilador e outros ruídos de fundo com um filtro de IA (RNNoise) que roda no seu computador.',
      es: 'Elimina teclado, clics del ratón, ventiladores y otros ruidos de fondo con un filtro de IA (RNNoise) que funciona en tu computadora.',
    ),
    NoiseLevel.maximum when noiseReductionSupported => tx(
      en: 'Everything in Strong, and your microphone goes silent between phrases, so nothing is heard while you are not speaking. Very soft speech may start a little late.',
      pt: 'Tudo do Forte, e o microfone fica mudo entre as frases, então nada é ouvido enquanto você não fala. Uma fala muito baixa pode começar um pouco atrasada.',
      es: 'Todo lo de Fuerte, y el micrófono queda en silencio entre frases, así que no se oye nada mientras no hablas. Una voz muy baja puede empezar un poco tarde.',
    ),
    NoiseLevel.strong => tx(
      en: 'On top of standard, turns on the low-cut filter, typing detector and the extra noise suppressor.',
      pt: 'Além do padrão, liga o filtro de graves, o detector de digitação e o supressor extra de ruído.',
      es: 'Además del estándar, activa el filtro de graves, el detector de tecleo y el supresor extra de ruido.',
    ),
    NoiseLevel.maximum => tx(
      en: 'As strong as possible: everything in Strong plus the extra volume adjustment. May clip your voice a little in very quiet places.',
      pt: 'O mais forte possível: tudo do Forte mais o ajuste extra de volume. Pode cortar um pouco a voz em lugares muito silenciosos.',
      es: 'Lo más fuerte posible: todo lo de Fuerte más el ajuste extra de volumen. Puede recortar un poco la voz en lugares muy silenciosos.',
    ),
  };

  static String cameraLabel(CameraQuality quality) => switch (quality) {
    CameraQuality.fullHd => tx(en: 'High: 1080p', pt: 'Alta: 1080p', es: 'Alta: 1080p'),
    CameraQuality.hd => tx(en: 'Medium: 720p', pt: 'Média: 720p', es: 'Media: 720p'),
    CameraQuality.sd => tx(en: 'Low: 480p', pt: 'Baixa: 480p', es: 'Baja: 480p'),
  };

  static String screenLabel(ScreenQuality quality) => switch (quality) {
    ScreenQuality.auto => tx(en: 'Automatic', pt: 'Automática', es: 'Automática'),
    ScreenQuality.high => tx(en: 'High: 1080p, 30 fps', pt: 'Alta: 1080p, 30 fps', es: 'Alta: 1080p, 30 fps'),
    ScreenQuality.medium => tx(en: 'Medium: 720p, 20 fps', pt: 'Média: 720p, 20 fps', es: 'Media: 720p, 20 fps'),
    ScreenQuality.low => tx(en: 'Low: 480p, 12 fps', pt: 'Baixa: 480p, 12 fps', es: 'Baja: 480p, 12 fps'),
  };

  static String audioLabel(AudioQuality quality) => switch (quality) {
    AudioQuality.high => tx(en: 'High fidelity', pt: 'Alta fidelidade', es: 'Alta fidelidad'),
    AudioQuality.economy => tx(en: 'Economy (low internet)', pt: 'Econômico (pouca internet)', es: 'Económico (poca conexión)'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(mediaSettingsProvider);
    final controller = ref.read(mediaSettingsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _MicrophonePicker(),
        const SizedBox(height: 14),
        const _MicrophoneTestTile(),
        const _Divider(),
        const _SpeakerPicker(),
        const SizedBox(height: 14),
        const _SoundTestTile(),
        const SizedBox(height: 14),
        const _DefaultMediaVolumeTile(),
        const _Divider(),
        _Label(tx(en: 'Microphone noise removal', pt: 'Remoção de ruído do microfone', es: 'Eliminación de ruido del micrófono')),
        _Choices<NoiseLevel>(
          prefix: 'settings_noise',
          values: NoiseLevel.values,
          selected: settings.noise,
          label: noiseLabel,
          onSelected: (value) => controller.update((current) => current.copyWith(noise: value)),
        ),
        const SizedBox(height: 6),
        _Hint(noiseHint(settings.noise)),
        const SizedBox(height: 10),
        _Toggle(
          key: const ValueKey('settings_echo'),
          title: tx(en: 'Remove speaker echo', pt: 'Eliminar eco no alto-falante', es: 'Eliminar eco del altavoz'),
          subtitle: tx(
            en: 'Avoids echo when you talk on speaker without headphones.',
            pt: 'Evita eco na chamada caso esteja falando no viva-voz sem fones.',
            es: 'Evita eco en la llamada si hablas en altavoz sin auriculares.',
          ),
          value: settings.echoCancellation,
          onChanged: (value) => controller.update((current) => current.copyWith(echoCancellation: value)),
        ),
        _Toggle(
          key: const ValueKey('settings_auto_gain'),
          title: tx(en: 'Automatic voice volume', pt: 'Ajuste automático do volume da voz', es: 'Ajuste automático del volumen de voz'),
          subtitle: tx(
            en: 'Keeps your voice at a steady volume for whoever is listening.',
            pt: 'Mantém sua voz em um volume estável para quem estiver te ouvindo.',
            es: 'Mantiene tu voz a un volumen estable para quien te escucha.',
          ),
          value: settings.autoGain,
          onChanged: (value) => controller.update((current) => current.copyWith(autoGain: value)),
        ),
        const _Divider(),
        _Label(tx(en: 'Audio quality', pt: 'Qualidade do áudio', es: 'Calidad del audio')),
        _Choices<AudioQuality>(
          prefix: 'settings_audio_quality',
          values: AudioQuality.values,
          selected: settings.audio,
          label: audioLabel,
          onSelected: (value) => controller.update((current) => current.copyWith(audio: value)),
        ),
        const SizedBox(height: 14),
        _Label(tx(en: 'Camera quality', pt: 'Qualidade da câmera', es: 'Calidad de la cámara')),
        _Choices<CameraQuality>(
          prefix: 'settings_camera_quality',
          values: CameraQuality.values,
          selected: settings.camera,
          label: cameraLabel,
          onSelected: (value) => controller.update((current) => current.copyWith(camera: value)),
        ),
        const SizedBox(height: 14),
        _Label(tx(en: 'Screen sharing quality', pt: 'Qualidade do compartilhamento de tela', es: 'Calidad al compartir pantalla')),
        _Choices<ScreenQuality>(
          prefix: 'settings_screen_quality',
          values: ScreenQuality.values,
          selected: settings.screen,
          label: screenLabel,
          onSelected: (value) => controller.update((current) => current.copyWith(screen: value)),
        ),
        const SizedBox(height: 6),
        _Hint(
          tx(
            en: 'Changes apply to the next call or voice channel you join.',
            pt: 'As mudanças valem para a próxima chamada ou canal de voz em que você entrar.',
            es: 'Los cambios se aplican a la próxima llamada o canal de voz al que entres.',
          ),
        ),
      ],
    );
  }
}

class _MicrophonePicker extends ConsumerStatefulWidget {
  const _MicrophonePicker();

  @override
  ConsumerState<_MicrophonePicker> createState() => _MicrophonePickerState();
}

class _MicrophonePickerState extends ConsumerState<_MicrophonePicker> {
  List<({String id, String label})> _devices = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final devices = await ref.read(microphoneListProvider)();
    if (mounted) setState(() => _devices = devices);
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(mediaSettingsProvider.select((settings) => settings.microphone));
    final known = _devices.any((device) => device.id == selected);
    final systemDefault = tx(en: 'System default', pt: 'Padrão do sistema', es: 'Predeterminado del sistema');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(tx(en: 'Microphone', pt: 'Microfone', es: 'Micrófono')),
        DropdownButtonFormField<String>(
          key: const ValueKey('settings_microphone'),
          initialValue: known ? selected : '',
          isExpanded: true,
          dropdownColor: AppColors.surfaceElevated,
          decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.mic_none, color: AppColors.neonCyan, size: 20)),
          items: [
            DropdownMenuItem(value: '', child: Text(systemDefault)),
            for (final (index, device) in _devices.indexed)
              DropdownMenuItem(
                value: device.id,
                child: Text(
                  device.label.isEmpty ? tx(en: 'Microphone ${index + 1}', pt: 'Microfone ${index + 1}', es: 'Micrófono ${index + 1}') : device.label,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onTap: _load,
          onChanged: (value) => ref.read(mediaSettingsProvider.notifier).update((current) => current.copyWith(microphone: value ?? '')),
        ),
      ],
    );
  }
}

enum _TestPhase { idle, recording, playing }

class _MicrophoneTestTile extends ConsumerStatefulWidget {
  const _MicrophoneTestTile();

  @override
  ConsumerState<_MicrophoneTestTile> createState() => _MicrophoneTestTileState();
}

class _MicrophoneTestTileState extends ConsumerState<_MicrophoneTestTile> {
  MicrophoneTest? _test;
  StreamSubscription<double>? _levels;
  Timer? _limit;
  _TestPhase _phase = _TestPhase.idle;
  double _level = 0;
  String? _warning;

  @override
  void dispose() {
    _limit?.cancel();
    unawaited(_levels?.cancel());
    unawaited(_test?.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    final test = _test ??= ref.read(microphoneTestFactoryProvider)();
    setState(() {
      _warning = null;
      _level = 0;
    });
    final RecorderFailure? failure;
    try {
      failure = await test.start(ref.read(mediaSettingsProvider));
    } on Object {
      _fail(
        tx(
          en: 'Could not use the microphone on this device.',
          pt: 'Não foi possível usar o microfone neste aparelho.',
          es: 'No se pudo usar el micrófono en este dispositivo.',
        ),
      );
      return;
    }
    if (!mounted) return;
    if (failure != null) {
      _fail(switch (failure) {
        RecorderFailure.permission => tx(
          en: 'No permission to use the microphone.',
          pt: 'Sem permissão para usar o microfone.',
          es: 'Sin permiso para usar el micrófono.',
        ),
        RecorderFailure.unsupported => tx(
          en: 'Could not use the microphone on this device.',
          pt: 'Não foi possível usar o microfone neste aparelho.',
          es: 'No se pudo usar el micrófono en este dispositivo.',
        ),
      });
      return;
    }
    _levels = test.levels.listen((level) {
      if (mounted) setState(() => _level = level);
    });
    _limit = Timer(MicrophoneTest.length, _stopAndPlay);
    setState(() => _phase = _TestPhase.recording);
  }

  void _fail(String warning) {
    if (!mounted) return;
    setState(() {
      _warning = warning;
      _phase = _TestPhase.idle;
    });
  }

  Future<void> _stopAndPlay() async {
    _limit?.cancel();
    unawaited(_levels?.cancel());
    _levels = null;
    final test = _test;
    if (test == null || !mounted) return;
    setState(() {
      _level = 0;
      _phase = _TestPhase.playing;
    });
    try {
      if (await test.stop()) await test.play().timeout(MicrophoneTest.length + const Duration(seconds: 3));
    } on Object {
      _fail(tx(en: 'Could not play the recording.', pt: 'Não foi possível tocar a gravação.', es: 'No se pudo reproducir la grabación.'));
      return;
    }
    if (mounted) setState(() => _phase = _TestPhase.idle);
  }

  @override
  Widget build(BuildContext context) {
    final recording = _phase == _TestPhase.recording;
    final playing = _phase == _TestPhase.playing;
    final hint =
        _warning ??
        switch (_phase) {
          _TestPhase.recording => tx(
            en: 'Say something: the bar shows your voice level. In a few seconds you will hear the recording.',
            pt: 'Fale algo: a barra mostra o volume da sua voz. Em alguns segundos você ouve a gravação.',
            es: 'Di algo: la barra muestra el volumen de tu voz. En unos segundos oirás la grabación.',
          ),
          _TestPhase.playing => tx(
            en: 'This is your voice as others will hear it.',
            pt: 'Esta é a sua voz como os outros vão ouvir.',
            es: 'Esta es tu voz como la oirán los demás.',
          ),
          _TestPhase.idle => tx(
            en: 'Records 5 seconds and plays it back. Nothing is saved or sent.',
            pt: 'Grava 5 segundos e toca de volta. Nada é guardado nem enviado.',
            es: 'Graba 5 segundos y lo reproduce. No se guarda ni se envía nada.',
          ),
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const ValueKey('settings_mic_test'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.neonCyan,
              side: const BorderSide(color: AppColors.neonCyan),
              padding: const EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: playing ? null : (recording ? _stopAndPlay : _start),
            icon: Icon(recording ? Icons.stop : Icons.mic, size: 18),
            label: Text(
              recording
                  ? tx(en: 'Stop and listen', pt: 'Parar e ouvir', es: 'Parar y escuchar')
                  : playing
                  ? tx(en: 'Playing…', pt: 'Reproduzindo…', es: 'Reproduciendo…')
                  : tx(en: 'Test microphone', pt: 'Testar microfone', es: 'Probar micrófono'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            key: const ValueKey('settings_mic_level'),
            value: _level,
            minHeight: 8,
            backgroundColor: AppColors.border,
            color: _level > 0.85 ? AppColors.neonRed : AppColors.neonCyan,
          ),
        ),
        const SizedBox(height: 6),
        Text(hint, style: TextStyle(color: _warning == null ? AppColors.textMuted : AppColors.neonRed, fontSize: 11)),
      ],
    );
  }
}

class _SpeakerPicker extends ConsumerStatefulWidget {
  const _SpeakerPicker();

  @override
  ConsumerState<_SpeakerPicker> createState() => _SpeakerPickerState();
}

class _SpeakerPickerState extends ConsumerState<_SpeakerPicker> {
  List<({String id, String label})> _devices = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final devices = await ref.read(speakerListProvider)();
    if (mounted) setState(() => _devices = devices);
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(mediaSettingsProvider.select((settings) => settings.speaker));
    final known = _devices.any((device) => device.id == selected);
    final systemDefault = tx(en: 'System default speaker', pt: 'Alto-falante padrão do sistema', es: 'Altavoz predeterminado del sistema');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(tx(en: 'Speaker (audio output)', pt: 'Alto-falante (saída de áudio)', es: 'Altavoz (salida de audio)')),
        DropdownButtonFormField<String>(
          key: const ValueKey('settings_speaker'),
          initialValue: known ? selected : '',
          isExpanded: true,
          dropdownColor: AppColors.surfaceElevated,
          decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.volume_up, color: AppColors.neonCyan, size: 20)),
          items: [
            DropdownMenuItem(value: '', child: Text(systemDefault)),
            for (final (index, device) in _devices.indexed)
              DropdownMenuItem(
                value: device.id,
                child: Text(
                  device.label.isEmpty ? tx(en: 'Speaker ${index + 1}', pt: 'Alto-falante ${index + 1}', es: 'Altavoz ${index + 1}') : device.label,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onTap: _load,
          onChanged: (value) {
            final id = value ?? '';
            ref.read(mediaSettingsProvider.notifier).update((current) => current.copyWith(speaker: id));
            if (id.isNotEmpty) {
              try {
                Helper.selectAudioOutput(id);
              } catch (_) {}
            }
          },
        ),
      ],
    );
  }
}

class _SoundTestTile extends ConsumerStatefulWidget {
  const _SoundTestTile();

  @override
  ConsumerState<_SoundTestTile> createState() => _SoundTestTileState();
}

class _SoundTestTileState extends ConsumerState<_SoundTestTile> {
  AudioPlayer? _player;
  bool _playing = false;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _playTestSound() async {
    if (_playing) return;
    setState(() => _playing = true);
    final settings = ref.read(mediaSettingsProvider);
    final player = _player ??= ref.read(testSoundPlayerProvider)();
    try {
      await player.play(AssetSource('sounds/new_message.mp3'), volume: settings.defaultMediaVolume);
      await player.onPlayerComplete.first.timeout(const Duration(seconds: 4));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const ValueKey('settings_test_sound'),
        icon: Icon(_playing ? Icons.volume_up : Icons.music_note, color: AppColors.neonCyan, size: 18),
        label: Text(
          _playing
              ? tx(en: 'Playing sound…', pt: 'Tocando som…', es: 'Reproduciendo sonido…')
              : tx(en: 'Test sound output', pt: 'Testar saída de som', es: 'Probar salida de sonido'),
          style: const TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold, fontSize: 13),
        ),
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: AppColors.neonCyan),
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: _playing ? null : _playTestSound,
      ),
    );
  }
}

class _DefaultMediaVolumeTile extends ConsumerWidget {
  const _DefaultMediaVolumeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(mediaSettingsProvider.select((s) => s.defaultMediaVolume));
    final pct = (volume * 100).round();
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tx(en: 'Default media volume', pt: 'Volume padrão das mídias', es: 'Volumen predeterminado de medios'),
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '$pct%',
                key: const ValueKey('volume_padrao_valor'),
                style: const TextStyle(color: AppColors.neonCyan, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tx(
              en: 'Applies to voice messages, videos and stories when you open them. You can still adjust each one. The ringtone follows the device volume.',
              pt: 'Vale para áudios de mensagem, vídeos e stories quando você abre. Em cada um ainda dá para ajustar na hora. O toque de chamada segue o volume do aparelho.',
              es: 'Vale para audios de mensajes, vídeos e historias al abrirlos. En cada uno aún puedes ajustar. El tono de llamada sigue el volumen del dispositivo.',
            ),
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
          Slider(
            key: const ValueKey('volume_padrao_slider'),
            value: volume,
            min: 0,
            max: 1,
            divisions: 20,
            activeColor: AppColors.neonCyan,
            label: '$pct%',
            onChanged: (v) {
              ref.read(mediaSettingsProvider.notifier).update((c) => c.copyWith(defaultMediaVolume: v));
            },
          ),
        ],
      ),
    );
  }
}

class _Choices<T extends Enum> extends StatelessWidget {
  const _Choices({required this.prefix, required this.values, required this.selected, required this.label, required this.onSelected});

  final String prefix;
  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      for (final value in values)
        ChoiceChip(key: ValueKey('${prefix}_${value.name}'), label: Text(label(value)), selected: value == selected, onSelected: (_) => onSelected(value)),
    ],
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({super.key, required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14)),
    subtitle: Text(subtitle, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
    value: value,
    activeThumbColor: AppColors.neonCyan,
    onChanged: onChanged,
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(color: AppColors.textMuted, fontSize: 11));
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 12),
    child: Divider(color: AppColors.border, height: 1),
  );
}
