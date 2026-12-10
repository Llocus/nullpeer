import 'dart:io';

import 'package:path/path.dart' as p;

import '../files/temporary_file.dart';
import 'voice_effects.dart';

Future<bool>? _available;
bool _known = false;

bool get mediaEffectsKnownAvailable => _known;

Future<bool> mediaEffectsAvailable() => _available ??= _probe().then((value) => _known = value);

Future<bool> _probe() async {
  if (!(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) return false;
  try {
    final result = await Process.run('ffmpeg', ['-hide_banner', '-version']);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

const _audioExtensions = {'.mp3', '.wav', '.ogg', '.oga', '.m4a', '.aac', '.flac', '.opus'};

Future<String?> renderMediaEffect(String input, VoiceEffect effect) async {
  if (!await mediaEffectsAvailable()) return null;
  final extension = p.extension(input).toLowerCase();
  final audio = _audioExtensions.contains(extension);
  final output = await temporaryPath('effect-${DateTime.now().microsecondsSinceEpoch}${audio ? '.m4a' : '.mp4'}');
  final arguments = [
    '-hide_banner',
    '-loglevel',
    'error',
    '-y',
    '-i',
    input,
    if (!audio) ...['-map', '0:v:0?', '-c:v', 'copy'],
    '-map',
    '0:a:0',
    '-af',
    effect.ffmpegFilter,
    '-c:a',
    'aac',
    '-b:a',
    '160k',
    if (!audio) ...['-movflags', '+faststart'],
    output,
  ];
  final result = await Process.run('ffmpeg', arguments);
  if (result.exitCode != 0 || !await File(output).exists()) {
    await deleteTemporary(output);
    return null;
  }
  return output;
}
