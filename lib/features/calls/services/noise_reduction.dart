import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/media_settings.dart';

typedef NoiseReductionInvoke = Future<Object?> Function(Map<String, Object?> arguments);

enum NoiseReductionMode { off, removeNoise, strong, voiceOnly }

NoiseReductionMode noiseReductionMode(NoiseLevel level) => switch (level) {
  NoiseLevel.off => NoiseReductionMode.off,
  NoiseLevel.standard => NoiseReductionMode.removeNoise,
  NoiseLevel.strong => NoiseReductionMode.strong,
  NoiseLevel.maximum => NoiseReductionMode.voiceOnly,
};

bool get noiseReductionSupported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.windows);

class NoiseReduction {
  NoiseReduction({NoiseReductionInvoke? invoke, bool? supported}) : _invoke = invoke ?? _native, _supported = supported ?? noiseReductionSupported;

  final NoiseReductionInvoke _invoke;
  final bool _supported;

  static Future<Object?> _native(Map<String, Object?> arguments) => WebRTC.invokeMethod<Object?, Map<String, Object?>>('setNoiseReduction', arguments);

  Future<bool> apply(MediaSettings settings) async {
    if (!_supported) return false;
    try {
      return await _invoke({'mode': noiseReductionMode(settings.noise).name}) == true;
    } on Object {
      return false;
    }
  }
}

final noiseReduction = NoiseReduction();
