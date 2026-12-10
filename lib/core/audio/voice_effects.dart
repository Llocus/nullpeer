import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../i18n/translations.dart';

enum VoiceEffect {
  none,
  chipmunk,
  deep,
  robot,
  echo,
  cave,
  radio,
  alien,
  megaphone;

  String get label => switch (this) {
    VoiceEffect.none => tx(en: 'No effect', pt: 'Sem efeito', es: 'Sin efecto'),
    VoiceEffect.chipmunk => tx(en: 'Chipmunk', pt: 'Esquilo', es: 'Ardilla'),
    VoiceEffect.deep => tx(en: 'Deep voice', pt: 'Voz grossa', es: 'Voz grave'),
    VoiceEffect.robot => tx(en: 'Robot', pt: 'Robô', es: 'Robot'),
    VoiceEffect.echo => tx(en: 'Echo', pt: 'Eco', es: 'Eco'),
    VoiceEffect.cave => tx(en: 'Cave', pt: 'Caverna', es: 'Cueva'),
    VoiceEffect.radio => tx(en: 'Old radio', pt: 'Rádio antigo', es: 'Radio antigua'),
    VoiceEffect.alien => 'Alien',
    VoiceEffect.megaphone => tx(en: 'Megaphone', pt: 'Megafone', es: 'Megáfono'),
  };

  IconData get icon => switch (this) {
    VoiceEffect.none => Icons.mic_none_rounded,
    VoiceEffect.chipmunk => Icons.pets_rounded,
    VoiceEffect.deep => Icons.keyboard_double_arrow_down_rounded,
    VoiceEffect.robot => Icons.smart_toy_rounded,
    VoiceEffect.echo => Icons.waves_rounded,
    VoiceEffect.cave => Icons.landscape_rounded,
    VoiceEffect.radio => Icons.radio_rounded,
    VoiceEffect.alien => Icons.rocket_launch_rounded,
    VoiceEffect.megaphone => Icons.campaign_rounded,
  };

  String get ffmpegFilter => switch (this) {
    VoiceEffect.none => 'anull',
    VoiceEffect.chipmunk => 'aresample=48000,asetrate=72000,aresample=48000,atempo=0.6667',
    VoiceEffect.deep => 'aresample=48000,asetrate=34560,aresample=48000,atempo=1.3889',
    VoiceEffect.robot => "afftfilt=real='hypot(re,im)*sin(0)':imag='hypot(re,im)*cos(0)':win_size=512:overlap=0.75",
    VoiceEffect.echo => 'aecho=0.8:0.88:300|600:0.45|0.25',
    VoiceEffect.cave => 'aecho=0.8:0.9:70|140|210|280:0.5|0.38|0.27|0.18',
    VoiceEffect.radio => 'highpass=f=300,lowpass=f=3000,volume=2.5,alimiter=limit=0.7',
    VoiceEffect.alien => 'aresample=48000,asetrate=60000,aresample=48000,atempo=0.8,vibrato=f=7:d=0.5',
    VoiceEffect.megaphone => 'highpass=f=500,lowpass=f=2600,volume=5,alimiter=limit=0.55',
  };
}

class Wav {
  const Wav(this.samples, this.sampleRate);

  final Float64List samples;
  final int sampleRate;

  static Wav? decode(Uint8List bytes) {
    if (bytes.length < 44) return null;
    final data = ByteData.sublistView(bytes);
    String tag(int offset) => String.fromCharCodes(bytes.sublist(offset, offset + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
    var offset = 12;
    int? channels;
    int? rate;
    int? bits;
    while (offset + 8 <= bytes.length) {
      final id = tag(offset);
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        if (data.getUint16(body, Endian.little) != 1) return null;
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        if (channels == null || rate == null || bits != 16 || channels < 1) return null;
        final end = math.min(bytes.length, body + size);
        final frames = (end - body) ~/ (2 * channels);
        final samples = Float64List(frames);
        for (var frame = 0; frame < frames; frame++) {
          var sum = 0.0;
          for (var channel = 0; channel < channels; channel++) {
            sum += data.getInt16(body + (frame * channels + channel) * 2, Endian.little);
          }
          samples[frame] = sum / channels / 32768;
        }
        return Wav(samples, rate);
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  Uint8List encode() {
    final bytes = Uint8List(44 + samples.length * 2);
    final data = ByteData.sublistView(bytes);
    void tag(int offset, String text) => bytes.setRange(offset, offset + 4, text.codeUnits);
    tag(0, 'RIFF');
    data.setUint32(4, 36 + samples.length * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    data.setUint32(40, samples.length * 2, Endian.little);
    for (var index = 0; index < samples.length; index++) {
      data.setInt16(44 + index * 2, (samples[index].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
    }
    return bytes;
  }
}

class _Biquad {
  _Biquad.lowpass(double cutoff, int rate, {double q = 0.707}) : this._(cutoff, rate, q, low: true);

  _Biquad.highpass(double cutoff, int rate, {double q = 0.707}) : this._(cutoff, rate, q, low: false);

  _Biquad._(double cutoff, int rate, double q, {required bool low}) {
    final w = 2 * math.pi * cutoff / rate;
    final alpha = math.sin(w) / (2 * q);
    final cosine = math.cos(w);
    final a0 = 1 + alpha;
    if (low) {
      _b0 = (1 - cosine) / 2 / a0;
      _b1 = (1 - cosine) / a0;
      _b2 = _b0;
    } else {
      _b0 = (1 + cosine) / 2 / a0;
      _b1 = -(1 + cosine) / a0;
      _b2 = _b0;
    }
    _a1 = -2 * cosine / a0;
    _a2 = (1 - alpha) / a0;
  }

  late final double _b0;
  late final double _b1;
  late final double _b2;
  late final double _a1;
  late final double _a2;
  double _x1 = 0;
  double _x2 = 0;
  double _y1 = 0;
  double _y2 = 0;

  double run(double x) {
    final y = _b0 * x + _b1 * _x1 + _b2 * _x2 - _a1 * _y1 - _a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}

class VoiceEffects {
  VoiceEffects._();

  static Future<Uint8List> applyToWav(Uint8List wav, VoiceEffect effect) async {
    if (effect == VoiceEffect.none) return wav;
    return compute(_applyIsolate, (wav, effect.index));
  }

  static Uint8List _applyIsolate((Uint8List, int) input) => applySync(input.$1, VoiceEffect.values[input.$2]);

  static Uint8List applySync(Uint8List wav, VoiceEffect effect) {
    final decoded = Wav.decode(wav);
    if (decoded == null || effect == VoiceEffect.none) return wav;
    return Wav(_normalize(process(decoded.samples, decoded.sampleRate, effect)), decoded.sampleRate).encode();
  }

  static Float64List process(Float64List input, int rate, VoiceEffect effect) => switch (effect) {
    VoiceEffect.none => input,
    VoiceEffect.chipmunk => pitchShift(input, rate, 1.6),
    VoiceEffect.deep => pitchShift(input, rate, 0.7),
    VoiceEffect.robot => _robot(input, rate),
    VoiceEffect.echo => _echo(input, rate),
    VoiceEffect.cave => _cave(input, rate),
    VoiceEffect.radio => _radio(input, rate),
    VoiceEffect.alien => _alien(input, rate),
    VoiceEffect.megaphone => _megaphone(input, rate),
  };

  static Float64List pitchShift(Float64List input, int rate, double factor) {
    final grain = (rate * 0.06).round();
    final hop = grain ~/ 4;
    final output = Float64List(input.length);
    final weight = Float64List(input.length);
    final window = Float64List.fromList([for (var index = 0; index < grain; index++) 0.5 - 0.5 * math.cos(2 * math.pi * index / (grain - 1))]);
    for (var start = 0; start < input.length; start += hop) {
      final span = grain * factor;
      final source = factor > 1 ? start - (span - grain) / 2 : start.toDouble();
      for (var index = 0; index < grain && start + index < input.length; index++) {
        final position = source + index * factor;
        final base = position.floor();
        if (base < 0 || base + 1 >= input.length) continue;
        final fraction = position - base;
        final sample = input[base] * (1 - fraction) + input[base + 1] * fraction;
        output[start + index] += sample * window[index];
        weight[start + index] += window[index];
      }
    }
    for (var index = 0; index < output.length; index++) {
      if (weight[index] > 1e-3) output[index] /= weight[index];
    }
    return output;
  }

  static Float64List _robot(Float64List input, int rate) {
    final output = Float64List(input.length);
    final delay = (rate * 0.009).round();
    for (var index = 0; index < input.length; index++) {
      final ring = math.sin(2 * math.pi * 55 * index / rate);
      final metal = index >= delay ? output[index - delay] * 0.55 : 0.0;
      output[index] = input[index] * (0.35 + 0.65 * ring) + metal;
    }
    return output;
  }

  static Float64List _echo(Float64List input, int rate) {
    final first = (rate * 0.3).round();
    final second = (rate * 0.6).round();
    final output = Float64List(input.length + second);
    for (var index = 0; index < output.length; index++) {
      var value = index < input.length ? input[index] : 0.0;
      if (index >= first && index - first < input.length) value += input[index - first] * 0.45;
      if (index >= second && index - second < input.length) value += input[index - second] * 0.25;
      output[index] = value;
    }
    return output;
  }

  static Float64List _cave(Float64List input, int rate) {
    final tail = (rate * 1.2).round();
    final length = input.length + tail;
    final wet = Float64List(length);
    for (final (seconds, feedback) in const [(0.0297, 0.78), (0.0371, 0.76), (0.0411, 0.74), (0.0437, 0.72)]) {
      final delay = (rate * seconds).round();
      final line = Float64List(length);
      for (var index = 0; index < length; index++) {
        final dry = index < input.length ? input[index] : 0.0;
        line[index] = dry + (index >= delay ? line[index - delay] * feedback : 0.0);
        wet[index] += line[index] * 0.25;
      }
    }
    final output = Float64List(length);
    for (var index = 0; index < length; index++) {
      output[index] = (index < input.length ? input[index] * 0.6 : 0.0) + wet[index] * 0.5;
    }
    return output;
  }

  static Float64List _bandpass(Float64List input, int rate, double low, double high) {
    final highpass = _Biquad.highpass(low, rate);
    final lowpass = _Biquad.lowpass(high, rate);
    final secondHigh = _Biquad.highpass(low, rate);
    final secondLow = _Biquad.lowpass(high, rate);
    return Float64List.fromList([for (final sample in input) secondLow.run(secondHigh.run(lowpass.run(highpass.run(sample))))]);
  }

  static Float64List _radio(Float64List input, int rate) {
    final random = math.Random(3);
    final band = _bandpass(input, rate, 320, 3000);
    return Float64List.fromList([for (final sample in band) _soft(sample * 3.2) * 0.8 + (random.nextDouble() - 0.5) * 0.012]);
  }

  static Float64List _megaphone(Float64List input, int rate) {
    final band = _bandpass(input, rate, 520, 2600);
    return Float64List.fromList([for (final sample in band) (sample * 6).clamp(-0.6, 0.6).toDouble()]);
  }

  static Float64List _alien(Float64List input, int rate) {
    final shifted = pitchShift(input, rate, 1.3);
    final output = Float64List(shifted.length);
    final depth = rate * 0.004;
    for (var index = 0; index < shifted.length; index++) {
      final offset = depth * (1 + math.sin(2 * math.pi * 6.5 * index / rate));
      final position = index - offset;
      final base = position.floor();
      var value = shifted[index];
      if (base >= 0 && base + 1 < shifted.length) {
        final fraction = position - base;
        value = shifted[base] * (1 - fraction) + shifted[base + 1] * fraction;
      }
      output[index] = value * (0.7 + 0.3 * math.sin(2 * math.pi * 32 * index / rate));
    }
    return output;
  }

  static double _soft(double value) {
    final e = math.exp(2 * value);
    return (e - 1) / (e + 1);
  }

  static Float64List _normalize(Float64List samples) {
    var peak = 0.0;
    for (final sample in samples) {
      peak = math.max(peak, sample.abs());
    }
    if (peak <= 0.95 || peak == 0) return samples;
    final gain = 0.95 / peak;
    for (var index = 0; index < samples.length; index++) {
      samples[index] *= gain;
    }
    return samples;
  }
}
