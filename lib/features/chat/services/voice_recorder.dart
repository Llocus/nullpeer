import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:record/record.dart';

import '../../../core/files/temporary_file.dart';
import '../models/attachment.dart';
import 'media_service.dart';

enum RecorderFailure { permission, unsupported }

class VoiceRecorder {
  VoiceRecorder({AudioRecorder? recorder}) : _recorder = recorder ?? AudioRecorder();

  static const maxDuration = Duration(minutes: 10);
  static const bars = 48;
  static const _config = RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1);

  final AudioRecorder _recorder;
  final List<double> _levels = [];
  StreamSubscription<Amplitude>? _amplitude;
  DateTime? _startedAt;

  bool get recording => _startedAt != null;

  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  Future<RecorderFailure?> start() async {
    if (recording) return null;
    if (!await _recorder.hasPermission()) return RecorderFailure.permission;
    if (!await _recorder.isEncoderSupported(_config.encoder)) return RecorderFailure.unsupported;
    _levels.clear();
    await _recorder.start(_config, path: await temporaryPath('voice-${DateTime.now().microsecondsSinceEpoch}.wav'));
    _startedAt = DateTime.now();
    _amplitude = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((amplitude) => _levels.add(amplitude.current));
    return null;
  }

  Future<PreparedFile?> stop() async {
    if (!recording) return null;
    final duration = elapsed;
    await _amplitude?.cancel();
    _amplitude = null;
    _startedAt = null;
    final path = await _recorder.stop();
    if (path == null || duration < const Duration(milliseconds: 600)) {
      if (path != null) await deleteTemporary(path);
      return null;
    }
    final bytes = await XFile(path).readAsBytes();
    await deleteTemporary(path);
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    return PreparedFile(
      bytes: bytes,
      name: 'voice-$stamp.wav',
      mime: 'audio/wav',
      kind: AttachmentKind.audio,
      durationMs: duration.inMilliseconds,
      waveform: base64Encode(waveform(_levels)),
    );
  }

  Future<void> cancel() async {
    if (!recording) return;
    await _amplitude?.cancel();
    _amplitude = null;
    _startedAt = null;
    await _recorder.cancel();
  }

  Future<void> dispose() async {
    await cancel();
    await _recorder.dispose();
  }

  static Uint8List waveform(List<double> decibels) {
    final result = Uint8List(bars);
    if (decibels.isEmpty) return result;
    for (var bar = 0; bar < bars; bar++) {
      final start = bar * decibels.length ~/ bars;
      final end = math.max(start + 1, (bar + 1) * decibels.length ~/ bars);
      var peak = -160.0;
      for (var index = start; index < end && index < decibels.length; index++) {
        if (decibels[index].isFinite) peak = math.max(peak, decibels[index]);
      }
      result[bar] = (((peak.clamp(-50.0, 0.0) + 50) / 50) * 255).round();
    }
    return result;
  }
}
