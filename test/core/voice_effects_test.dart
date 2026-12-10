import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/audio/voice_effects.dart';

Uint8List tone({int rate = 16000, double seconds = 1, double frequency = 220}) {
  final samples = Float64List((rate * seconds).round());
  for (var index = 0; index < samples.length; index++) {
    samples[index] = 0.5 * math.sin(2 * math.pi * frequency * index / rate);
  }
  return Wav(samples, rate).encode();
}

int crossings(Float64List samples) {
  var count = 0;
  for (var index = 1; index < samples.length; index++) {
    if ((samples[index - 1] < 0) != (samples[index] < 0)) count++;
  }
  return count;
}

void main() {
  test('a wav round-trips through decode and encode', () {
    final wav = tone();
    final decoded = Wav.decode(wav)!;
    expect(decoded.sampleRate, 16000);
    expect(decoded.samples.length, 16000);
    expect(decoded.encode(), wav);
  });

  test('every effect returns a valid, non-silent wav without clipping', () {
    for (final effect in VoiceEffect.values) {
      final result = Wav.decode(VoiceEffects.applySync(tone(), effect));
      expect(result, isNotNull, reason: effect.name);
      expect(result!.sampleRate, 16000, reason: effect.name);
      expect(result.samples.length, greaterThanOrEqualTo(16000), reason: effect.name);
      final peak = result.samples.fold<double>(0, (peak, sample) => math.max(peak, sample.abs()));
      expect(peak, greaterThan(0.05), reason: effect.name);
      expect(peak, lessThanOrEqualTo(1.0), reason: effect.name);
    }
  });

  test('chipmunk raises the pitch and deep voice lowers it, keeping the length', () {
    final input = Wav.decode(tone())!.samples;
    final high = VoiceEffects.pitchShift(input, 16000, 1.6);
    final low = VoiceEffects.pitchShift(input, 16000, 0.7);
    expect(high.length, input.length);
    expect(low.length, input.length);
    expect(crossings(high) / crossings(input), closeTo(1.6, 0.25));
    expect(crossings(low) / crossings(input), closeTo(0.7, 0.15));
  });

  test('anything that is not a 16-bit pcm wav is returned unchanged', () {
    final bytes = Uint8List.fromList(List.filled(100, 7));
    expect(VoiceEffects.applySync(bytes, VoiceEffect.robot), same(bytes));
  });

  test('every effect has an ffmpeg filter for videos', () {
    for (final effect in VoiceEffect.values) {
      expect(effect.ffmpegFilter, isNotEmpty);
    }
  });
}
