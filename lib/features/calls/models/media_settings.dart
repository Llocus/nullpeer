import 'dart:convert';

enum NoiseLevel { off, standard, strong, maximum }

enum CameraQuality {
  fullHd(1920, 1080, 30, 2500000),
  hd(1280, 720, 30, 1500000),
  sd(640, 480, 24, 800000);

  const CameraQuality(this.width, this.height, this.frameRate, this.bitrate);

  final int width;
  final int height;
  final int frameRate;
  final int bitrate;
}

enum ScreenQuality {
  auto(1280, 720, 20, 2000000),
  high(1920, 1080, 30, 4000000),
  medium(1280, 720, 20, 2000000),
  low(854, 480, 12, 800000);

  const ScreenQuality(this.width, this.height, this.frameRate, this.bitrate);

  final int width;
  final int height;
  final int frameRate;
  final int bitrate;
}

const automaticScreenLevels = [ScreenQuality.low, ScreenQuality.medium, ScreenQuality.high];

bool isTransmissionLimited(String? reason) => reason == 'bandwidth' || reason == 'cpu';

ScreenQuality nextAdaptiveScreenQuality({required ScreenQuality current, required int badConsecutive, required int goodConsecutive}) {
  final index = automaticScreenLevels.indexOf(current);
  if (index < 0) return ScreenQuality.medium;
  if (badConsecutive >= 2 && index > 0) return automaticScreenLevels[index - 1];
  if (goodConsecutive >= 6 && index < automaticScreenLevels.length - 1) return automaticScreenLevels[index + 1];
  return current;
}

enum AudioQuality {
  high(64000),
  economy(20000);

  const AudioQuality(this.bitrate);

  final int bitrate;
}

class MediaSettings {
  const MediaSettings({
    this.noise = NoiseLevel.standard,
    this.echoCancellation = true,
    this.autoGain = true,
    this.microphone = '',
    this.speaker = '',
    this.defaultMediaVolume = 1.0,
    this.camera = CameraQuality.hd,
    this.screen = ScreenQuality.auto,
    this.audio = AudioQuality.high,
  });

  final NoiseLevel noise;
  final bool echoCancellation;
  final bool autoGain;
  final String microphone;
  final String speaker;
  final double defaultMediaVolume;
  final CameraQuality camera;
  final ScreenQuality screen;
  final AudioQuality audio;

  static const maxDeviceId = 256;

  MediaSettings copyWith({
    NoiseLevel? noise,
    bool? echoCancellation,
    bool? autoGain,
    String? microphone,
    String? speaker,
    double? defaultMediaVolume,
    CameraQuality? camera,
    ScreenQuality? screen,
    AudioQuality? audio,
  }) => MediaSettings(
    noise: noise ?? this.noise,
    echoCancellation: echoCancellation ?? this.echoCancellation,
    autoGain: autoGain ?? this.autoGain,
    microphone: microphone ?? this.microphone,
    speaker: speaker ?? this.speaker,
    defaultMediaVolume: defaultMediaVolume ?? this.defaultMediaVolume,
    camera: camera ?? this.camera,
    screen: screen ?? this.screen,
    audio: audio ?? this.audio,
  );

  Map<String, dynamic> audioConstraints() {
    final suppress = noise != NoiseLevel.off;
    final extras = noise == NoiseLevel.strong || noise == NoiseLevel.maximum;
    return {
      'echoCancellation': echoCancellation,
      'noiseSuppression': suppress,
      'autoGainControl': autoGain,
      'highpassFilter': suppress,
      if (microphone.isNotEmpty) 'deviceId': {'exact': microphone},
      if (extras)
        'optional': [
          {'googNoiseSuppression': true},
          {'googNoiseSuppression2': true},
          {'googTypingNoiseDetection': true},
          if (noise == NoiseLevel.maximum) {'googAutoGainControl2': true},
        ],
    };
  }

  Map<String, dynamic> cameraConstraints({required bool mobile}) => {
    if (mobile) 'facingMode': 'user',
    'width': {'ideal': camera.width},
    'height': {'ideal': camera.height},
    'frameRate': {'ideal': camera.frameRate},
  };

  Map<String, dynamic> toJson() => {
    'noise': noise.name,
    'echo': echoCancellation,
    'gain': autoGain,
    if (microphone.isNotEmpty) 'microphone': microphone,
    if (speaker.isNotEmpty) 'speaker': speaker,
    'media_volume': defaultMediaVolume,
    'camera': camera.name,
    'screen': screen.name,
    'audio': audio.name,
  };

  static MediaSettings fromJson(Object? json) {
    if (json is! Map) return const MediaSettings();
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) => values.where((value) => value.name == name).firstOrNull ?? fallback;
    final microphone = json['microphone'];
    final speaker = json['speaker'];
    final volume = json['media_volume'];
    final echo = json['echo'];
    final gain = json['gain'];
    return MediaSettings(
      noise: pick(NoiseLevel.values, json['noise'], NoiseLevel.standard),
      echoCancellation: echo is bool ? echo : true,
      autoGain: gain is bool ? gain : true,
      microphone: microphone is String && microphone.length <= maxDeviceId ? microphone : '',
      speaker: speaker is String && speaker.length <= maxDeviceId ? speaker : '',
      defaultMediaVolume: (volume is num ? volume.toDouble() : 1.0).clamp(0.0, 1.0),
      camera: pick(CameraQuality.values, json['camera'], CameraQuality.hd),
      screen: pick(ScreenQuality.values, json['screen'], ScreenQuality.auto),
      audio: pick(AudioQuality.values, json['audio'], AudioQuality.high),
    );
  }

  static MediaSettings decode(String? raw) {
    if (raw == null || raw.isEmpty) return const MediaSettings();
    try {
      return fromJson(jsonDecode(raw));
    } on FormatException {
      return const MediaSettings();
    }
  }

  String encode() => jsonEncode(toJson());
}
