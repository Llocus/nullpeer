import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../../../core/files/temporary_file.dart';
import '../../chat/services/voice_recorder.dart';
import '../models/media_settings.dart';

class MicrophoneTest {
  MicrophoneTest({AudioRecorder? recorder, AudioPlayer? player}) : _recorder = recorder ?? AudioRecorder(), _player = player ?? AudioPlayer();

  static const length = Duration(seconds: 5);
  static const _floor = -60.0;

  final AudioRecorder _recorder;
  final AudioPlayer _player;
  String? _path;

  static double level(double decibels) => ((decibels - _floor) / -_floor).clamp(0.0, 1.0);

  static RecordConfig config(MediaSettings settings, InputDevice? device) => RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    numChannels: 1,
    device: device,
    echoCancel: settings.echoCancellation,
    noiseSuppress: settings.noise != NoiseLevel.off,
    autoGain: settings.autoGain,
  );

  Stream<double> get levels => _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).map((amplitude) => level(amplitude.current));

  Future<RecorderFailure?> start(MediaSettings settings) async {
    await _discard();
    if (!await _recorder.hasPermission()) return RecorderFailure.permission;
    if (!await _recorder.isEncoderSupported(AudioEncoder.wav)) return RecorderFailure.unsupported;
    final device = settings.microphone.isEmpty ? null : (await _recorder.listInputDevices()).where((device) => device.id == settings.microphone).firstOrNull;
    await _recorder.start(config(settings, device), path: await temporaryPath('mic-test-${DateTime.now().microsecondsSinceEpoch}.wav'));
    return null;
  }

  Future<bool> stop() async {
    _path = await _recorder.stop();
    return _path != null;
  }

  Future<void> play() async {
    final path = _path;
    if (path == null) return;
    final done = _player.onPlayerComplete.first;
    await _player.play(kIsWeb ? UrlSource(path) : DeviceFileSource(path));
    await done;
  }

  Future<void> _discard() async {
    final path = _path;
    _path = null;
    if (path != null) await deleteTemporary(path);
  }

  Future<void> dispose() async {
    if (await _recorder.isRecording()) await _recorder.stop();
    await _player.dispose();
    await _recorder.dispose();
    await _discard();
  }
}
