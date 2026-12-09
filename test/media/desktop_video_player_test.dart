import 'dart:async';

import 'package:nullpeer/features/media/services/desktop_video_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class FakePlatform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>();
  final played = <int>[];

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;

  @override
  Future<void> play(int playerId) async => played.add(playerId);
}

void main() {
  test('a failed hardware decoder does not stop a video that keeps playing in software, other errors still do', () async {
    final inner = FakePlatform();
    final player = DesktopVideoPlayer(inner);
    final seen = <Object>[];
    final errors = <Object>[];
    player.videoEventsFor(7).listen(seen.add, onError: errors.add);
    inner.events
      ..add(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(seconds: 6), size: const Size(640, 360)))
      ..addError(PlatformException(code: '', message: 'Failed to allocate AVHWDeviceContext.'))
      ..addError(PlatformException(code: '', message: 'Could not create the d3d11va decoder'))
      ..addError(PlatformException(code: '', message: 'Failed to open http://127.0.0.1/m/x.mp4'));
    await Future<void>.delayed(Duration.zero);
    expect(seen, hasLength(1));
    expect(errors.map((error) => (error as PlatformException).message), ['Failed to open http://127.0.0.1/m/x.mp4']);
    await player.play(7);
    expect(inner.played, [7]);
  });
}
