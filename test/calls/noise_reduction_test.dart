import 'package:nullpeer/features/calls/models/media_settings.dart';
import 'package:nullpeer/features/calls/services/noise_reduction.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard removes noise, strong turns down the gaps and maximum silences them', () {
    expect(noiseReductionMode(NoiseLevel.off), NoiseReductionMode.off);
    expect(noiseReductionMode(NoiseLevel.standard), NoiseReductionMode.removeNoise);
    expect(noiseReductionMode(NoiseLevel.strong), NoiseReductionMode.strong);
    expect(noiseReductionMode(NoiseLevel.maximum), NoiseReductionMode.voiceOnly);
  });

  test('the chosen level reaches the native filter on desktop', () async {
    final sent = <Map<String, Object?>>[];
    final reduction = NoiseReduction(
      supported: true,
      invoke: (arguments) async {
        sent.add(arguments);
        return true;
      },
    );

    expect(await reduction.apply(const MediaSettings(noise: NoiseLevel.maximum)), isTrue);
    expect(await reduction.apply(const MediaSettings(noise: NoiseLevel.standard)), isTrue);
    expect(await reduction.apply(const MediaSettings(noise: NoiseLevel.off)), isTrue);
    expect(sent, [
      {'mode': 'voiceOnly'},
      {'mode': 'removeNoise'},
      {'mode': 'off'},
    ]);
  });

  test('platforms without the native filter and plugin failures leave the call working', () async {
    var calls = 0;
    final unsupported = NoiseReduction(
      supported: false,
      invoke: (_) async {
        calls++;
        return true;
      },
    );
    expect(await unsupported.apply(const MediaSettings(noise: NoiseLevel.strong)), isFalse);
    expect(calls, 0);

    final failing = NoiseReduction(supported: true, invoke: (_) async => throw StateError('no plugin'));
    expect(await failing.apply(const MediaSettings(noise: NoiseLevel.strong)), isFalse);
  });
}
