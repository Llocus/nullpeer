import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/files/soundboard_folder.dart';
import '../../../core/files/temporary_file.dart';
import '../../../core/i18n/translations.dart';
import '../services/soundboard_service.dart';

class SoundboardSound {
  const SoundboardSound({required this.id, required this.label, this.asset, this.path});

  final String id;
  final String label;
  final String? asset;
  final String? path;

  bool get custom => path != null;

  Future<Uint8List?> load() async {
    final asset = this.asset;
    if (asset != null) return (await rootBundle.load(asset)).buffer.asUint8List();
    final path = this.path;
    return path == null ? null : readSoundboardFile(path);
  }
}

List<SoundboardSound> builtinSounds() => [
  SoundboardSound(
    id: 'airhorn',
    label: tx(en: 'Air horn', pt: 'Buzina', es: 'Bocina'),
    asset: 'assets/soundboard/airhorn.mp3',
  ),
  SoundboardSound(
    id: 'applause',
    label: tx(en: 'Applause', pt: 'Aplausos', es: 'Aplausos'),
    asset: 'assets/soundboard/applause.mp3',
  ),
  SoundboardSound(id: 'rimshot', label: 'Ba dum tss', asset: 'assets/soundboard/rimshot.mp3'),
  SoundboardSound(
    id: 'sad_trombone',
    label: tx(en: 'Sad trombone', pt: 'Trombone triste', es: 'Trombón triste'),
    asset: 'assets/soundboard/sad_trombone.mp3',
  ),
  SoundboardSound(
    id: 'tada',
    label: tx(en: 'Ta-da!', pt: 'Tcharam!', es: '¡Tachán!'),
    asset: 'assets/soundboard/tada.mp3',
  ),
  SoundboardSound(
    id: 'crickets',
    label: tx(en: 'Crickets', pt: 'Grilos', es: 'Grillos'),
    asset: 'assets/soundboard/crickets.mp3',
  ),
  SoundboardSound(id: 'boing', label: 'Boing', asset: 'assets/soundboard/boing.mp3'),
  SoundboardSound(id: 'pew', label: 'Pew!', asset: 'assets/soundboard/pew.mp3'),
];

final soundboardSoundsProvider = FutureProvider.autoDispose<List<SoundboardSound>>((ref) async {
  final files = await listSoundboardFiles();
  return [...builtinSounds(), for (final (name, path) in files) SoundboardSound(id: 'file:$path', label: name, path: path)];
});

class SoundboardServiceHolder extends Notifier<SoundboardService?> {
  @override
  SoundboardService? build() => null;

  void set(SoundboardService? service) => state = service;
}

final soundboardServiceProvider = NotifierProvider<SoundboardServiceHolder, SoundboardService?>(SoundboardServiceHolder.new);

class SoundboardVolume extends Notifier<double> {
  static const _key = 'nullpeer.soundboard_volume';

  @override
  double build() {
    unawaited(_load());
    return 0.7;
  }

  Future<void> _load() async {
    final stored = (await SharedPreferences.getInstance()).getDouble(_key);
    if (stored != null && ref.mounted) state = stored.clamp(0.0, 1.0);
  }

  Future<void> set(double value) async {
    state = value.clamp(0.0, 1.0);
    await (await SharedPreferences.getInstance()).setDouble(_key, state);
  }
}

final soundboardVolumeProvider = NotifierProvider<SoundboardVolume, double>(SoundboardVolume.new);

String extensionOf(Uint8List bytes) {
  String tag(int start) => bytes.length >= start + 4 ? String.fromCharCodes(bytes.sublist(start, start + 4)) : '';
  if (tag(0) == 'RIFF') return 'wav';
  if (tag(0) == 'OggS') return 'ogg';
  if (tag(0) == 'fLaC') return 'flac';
  if (tag(4) == 'ftyp') return 'm4a';
  return 'mp3';
}

class SoundboardPlayer {
  static const _maxPlayers = 4;
  final List<AudioPlayer> _players = [];
  var _next = 0;
  var _counter = 0;

  Future<void> play(Uint8List bytes, double volume) async {
    if (volume <= 0) return;
    try {
      final AudioPlayer player;
      if (_players.length < _maxPlayers) {
        player = AudioPlayer();
        await player.setReleaseMode(ReleaseMode.stop);
        _players.add(player);
      } else {
        player = _players[_next];
        _next = (_next + 1) % _maxPlayers;
        await player.stop();
      }
      final source = await writeTemporary('soundboard-${_counter++ % 8}.${extensionOf(bytes)}', bytes);
      await player.play(kIsWeb ? UrlSource(source) : DeviceFileSource(source), volume: volume);
    } on Exception {
      return;
    }
  }

  Future<void> dispose() async {
    for (final player in _players) {
      await player.dispose();
    }
    _players.clear();
  }
}

final soundboardPlayerProvider = Provider<SoundboardPlayer>((ref) {
  final player = SoundboardPlayer();
  ref.onDispose(() => unawaited(player.dispose()));
  return player;
});
