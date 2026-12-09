import 'dart:async';

import 'package:nullpeer/core/preferences/app_preferences.dart';
import 'package:nullpeer/core/preferences/preferences_provider.dart';
import 'package:nullpeer/features/calls/models/media_settings.dart';
import 'package:nullpeer/features/calls/providers/media_settings_provider.dart';
import 'package:nullpeer/features/calls/services/microphone_test.dart';
import 'package:nullpeer/features/chat/services/voice_recorder.dart';
import 'package:nullpeer/features/settings/widgets/audio_video_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeMicrophoneTest implements MicrophoneTest {
  final levelStream = StreamController<double>.broadcast();
  MediaSettings? startedWith;
  RecorderFailure? failure;
  bool stopped = false;
  bool played = false;

  @override
  Stream<double> get levels => levelStream.stream;

  @override
  Future<RecorderFailure?> start(MediaSettings settings) async {
    startedWith = settings;
    return failure;
  }

  @override
  Future<bool> stop() async => stopped = true;

  @override
  Future<void> play() async => played = true;

  @override
  Future<void> dispose() => levelStream.close();
}

void main() {
  group('MediaSettings', () {
    test('standard noise asks for the basic filters and the hum filter', () {
      final constraints = const MediaSettings().audioConstraints();
      expect(constraints, {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true, 'highpassFilter': true});
    });

    test('off disables suppression and keeps the other switches', () {
      final constraints = const MediaSettings(noise: NoiseLevel.off, echoCancellation: false).audioConstraints();
      expect(constraints['noiseSuppression'], isFalse);
      expect(constraints['echoCancellation'], isFalse);
      expect(constraints['highpassFilter'], isFalse);
      expect(constraints.containsKey('optional'), isFalse);
    });

    test('strong adds the extra filters and maximum adds the extra gain', () {
      final strong = const MediaSettings(noise: NoiseLevel.strong).audioConstraints()['optional'] as List;
      final maximum = const MediaSettings(noise: NoiseLevel.maximum).audioConstraints()['optional'] as List;
      expect(strong, hasLength(3));
      expect(strong[2], {'googTypingNoiseDetection': true});
      expect(maximum, hasLength(4));
      expect(maximum.last, {'googAutoGainControl2': true});
    });

    test('adaptive screen quality adapts based on transmission stats', () {
      expect(isTransmissionLimited('bandwidth'), isTrue);
      expect(isTransmissionLimited('cpu'), isTrue);
      expect(isTransmissionLimited('none'), isFalse);
      expect(isTransmissionLimited(null), isFalse);

      expect(nextAdaptiveScreenQuality(current: ScreenQuality.medium, badConsecutive: 1, goodConsecutive: 0), ScreenQuality.medium);
      expect(nextAdaptiveScreenQuality(current: ScreenQuality.medium, badConsecutive: 2, goodConsecutive: 0), ScreenQuality.low);
      expect(nextAdaptiveScreenQuality(current: ScreenQuality.low, badConsecutive: 5, goodConsecutive: 0), ScreenQuality.low);

      expect(nextAdaptiveScreenQuality(current: ScreenQuality.medium, badConsecutive: 0, goodConsecutive: 5), ScreenQuality.medium);
      expect(nextAdaptiveScreenQuality(current: ScreenQuality.medium, badConsecutive: 0, goodConsecutive: 6), ScreenQuality.high);
      expect(nextAdaptiveScreenQuality(current: ScreenQuality.high, badConsecutive: 0, goodConsecutive: 10), ScreenQuality.high);
    });

    test('a chosen microphone is required exactly', () {
      expect(const MediaSettings(microphone: 'mic-2').audioConstraints()['deviceId'], {'exact': 'mic-2'});
    });

    test('camera constraints follow the chosen quality', () {
      final constraints = const MediaSettings(camera: CameraQuality.fullHd).cameraConstraints(mobile: true);
      expect(constraints['facingMode'], 'user');
      expect(constraints['width'], {'ideal': 1920});
      expect(constraints['height'], {'ideal': 1080});
      expect(const MediaSettings().cameraConstraints(mobile: false).containsKey('facingMode'), isFalse);
    });

    test('encode and decode round trip', () {
      const settings = MediaSettings(
        noise: NoiseLevel.maximum,
        echoCancellation: false,
        autoGain: false,
        microphone: 'usb',
        speaker: 'speakers-1',
        defaultMediaVolume: 0.75,
        camera: CameraQuality.sd,
        screen: ScreenQuality.low,
        audio: AudioQuality.economy,
      );
      final decoded = MediaSettings.decode(settings.encode());
      expect(decoded.encode(), settings.encode());
      expect(decoded.speaker, 'speakers-1');
      expect(decoded.defaultMediaVolume, 0.75);
    });

    test('bad stored values fall back to defaults', () {
      expect(MediaSettings.decode('not json').encode(), const MediaSettings().encode());
      expect(MediaSettings.decode('[1,2]').encode(), const MediaSettings().encode());
      final decoded = MediaSettings.decode(
        '{"noise":"loud","echo":"yes","camera":"8k","microphone":"${'x' * 300}","speaker":"${'y' * 300}","media_volume":"loud"}',
      );
      expect(decoded.noise, NoiseLevel.standard);
      expect(decoded.echoCancellation, isTrue);
      expect(decoded.camera, CameraQuality.hd);
      expect(decoded.microphone, isEmpty);
      expect(decoded.speaker, isEmpty);
      expect(decoded.defaultMediaVolume, 1.0);
    });

    test('microphone level maps decibels to the meter', () {
      expect(MicrophoneTest.level(-160), 0);
      expect(MicrophoneTest.level(-30), closeTo(0.5, 0.001));
      expect(MicrophoneTest.level(0), 1);
    });

    test('the recorder follows the chosen filters', () {
      final config = MicrophoneTest.config(const MediaSettings(noise: NoiseLevel.off, autoGain: false), null);
      expect(config.noiseSuppress, isFalse);
      expect(config.autoGain, isFalse);
      expect(config.echoCancel, isTrue);
    });
  });

  group('mediaSettingsProvider', () {
    test('changes are saved and read back', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = AppPreferences(await SharedPreferences.getInstance());
      final first = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
      await first.read(mediaSettingsProvider.notifier).update((current) => current.copyWith(noise: NoiseLevel.strong, camera: CameraQuality.sd));
      first.dispose();
      final second = ProviderContainer(overrides: [appPreferencesProvider.overrideWithValue(preferences)]);
      expect(second.read(mediaSettingsProvider).noise, NoiseLevel.strong);
      expect(second.read(mediaSettingsProvider).camera, CameraQuality.sd);
      second.dispose();
    });
  });

  group('AudioVideoSection', () {
    late AppPreferences preferences;
    late FakeMicrophoneTest microphone;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = AppPreferences(await SharedPreferences.getInstance());
      microphone = FakeMicrophoneTest();
    });

    Future<ProviderContainer> pump(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(preferences),
            microphoneListProvider.overrideWithValue(() async => [(id: 'usb-mic', label: 'USB Mic')]),
            speakerListProvider.overrideWithValue(() async => [(id: 'usb-speaker', label: 'USB Speaker')]),
            microphoneTestFactoryProvider.overrideWithValue(() => microphone),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: AudioVideoSection())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(AudioVideoSection)));
    }

    testWidgets('choices are applied and saved', (tester) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('settings_noise_maximum')));
      await tester.tap(find.byKey(const ValueKey('settings_screen_quality_high')));
      await tester.tap(find.byKey(const ValueKey('settings_echo')));
      await tester.pumpAndSettle();
      final settings = container.read(mediaSettingsProvider);
      expect(settings.noise, NoiseLevel.maximum);
      expect(settings.screen, ScreenQuality.high);
      expect(settings.echoCancellation, isFalse);
      expect(MediaSettings.decode(preferences.mediaSettings).noise, NoiseLevel.maximum);
    });

    testWidgets('a microphone can be picked from the list', (tester) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('settings_microphone')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USB Mic').last);
      await tester.pumpAndSettle();
      expect(container.read(mediaSettingsProvider).microphone, 'usb-mic');
    });

    testWidgets('the microphone test records with the current settings and plays back', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('settings_noise_off')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_mic_test')));
      await tester.pump();
      expect(microphone.startedWith?.noise, NoiseLevel.off);
      microphone.levelStream.add(0.6);
      await tester.pump();
      final meter = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('settings_mic_level')));
      expect(meter.value, 0.6);
      expect(find.text('Stop and listen'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings_mic_test')));
      await tester.pumpAndSettle();
      expect(microphone.stopped, isTrue);
      expect(microphone.played, isTrue);
    });

    testWidgets('a missing permission is explained', (tester) async {
      microphone.failure = RecorderFailure.permission;
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('settings_mic_test')));
      await tester.pumpAndSettle();
      expect(find.text('No permission to use the microphone.'), findsOneWidget);
      expect(microphone.played, isFalse);
    });

    testWidgets('a speaker can be picked from the list', (tester) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('settings_speaker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USB Speaker').last);
      await tester.pumpAndSettle();
      expect(container.read(mediaSettingsProvider).speaker, 'usb-speaker');
    });

    testWidgets('default media volume slider adjusts and saves volume', (tester) async {
      final container = await pump(tester);
      expect(find.byKey(const ValueKey('volume_padrao_valor')), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      final slider = find.byKey(const ValueKey('volume_padrao_slider'));
      expect(slider, findsOneWidget);
      final topLeft = tester.getTopLeft(slider);
      final bottomRight = tester.getBottomRight(slider);
      await tester.tapAt(Offset((topLeft.dx + bottomRight.dx) / 2, (topLeft.dy + bottomRight.dy) / 2));
      await tester.pumpAndSettle();
      final volume = container.read(mediaSettingsProvider).defaultMediaVolume;
      expect(volume, closeTo(0.5, 0.1));
    });
  });
}
