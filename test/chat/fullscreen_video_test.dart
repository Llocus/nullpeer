import 'dart:async';

import 'package:nullpeer/core/i18n/translations.dart';
import 'package:nullpeer/features/chat/widgets/media_player_card.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class FakeVideoPlatform extends VideoPlayerPlatform {
  final _events = <int, StreamController<VideoEvent>>{};
  final played = <bool>[];
  Duration position = Duration.zero;
  double volume = 1;
  var _next = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _next++;
    final events = _events[id] = StreamController<VideoEvent>();
    events.add(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(minutes: 2), size: const Size(1920, 1080)));
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> play(int playerId) async => played.add(true);

  @override
  Future<void> pause(int playerId) async => played.add(false);

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async => this.volume = volume;

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async => this.position = position;

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> dispose(int playerId) async => _events.remove(playerId)?.close();

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const ColoredBox(color: Colors.blueGrey);
}

void main() {
  late FakeVideoPlatform platform;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await I18n.instance.setPreference(AppLanguage.english);
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: FullScreenVideo(url: 'http://127.0.0.1/video.mp4', title: 'Movie'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  double controlsOpacity(WidgetTester tester) => tester.widget<AnimatedOpacity>(find.byKey(const ValueKey('fullscreen_video_controls'))).opacity;

  testWidgets('controls hide after the mouse rests and come back when it moves', (tester) async {
    await open(tester);
    expect(platform.played, contains(true));
    expect(controlsOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(controlsOpacity(tester), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 300));
    await mouse.moveTo(const Offset(620, 320));
    await tester.pump();
    expect(controlsOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(controlsOpacity(tester), 0);
    await mouse.removePointer();
  });

  testWidgets('space pauses, arrows skip and the volume slider changes the volume', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(platform.played.last, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(platform.position, const Duration(seconds: 5));
    final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: tester.getCenter(find.byKey(const ValueKey('fullscreen_video_mute'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await hover.moveTo(tester.getCenter(find.byKey(const ValueKey('fullscreen_video_volume'))));
    await tester.pump();
    await tester.drag(find.byKey(const ValueKey('fullscreen_video_volume')), const Offset(-200, 0));
    await tester.pump();
    expect(platform.volume, 0);
    await hover.removePointer();
    await tester.pump(const Duration(seconds: 4));
  });
}
