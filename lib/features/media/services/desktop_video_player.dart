import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class DesktopVideoPlayer extends VideoPlayerPlatform {
  DesktopVideoPlayer(this._inner);

  final VideoPlayerPlatform _inner;

  static const _hardwareDecoding = ['avhwdevicecontext', 'hwdec', 'hardware decod', 'd3d11va', 'dxva2', 'vaapi', 'vdpau', 'nvdec', 'cuda'];

  static bool active = false;

  static void register() {
    active = true;
    VideoPlayerMediaKit.ensureInitialized(linux: true, windows: true);
    VideoPlayerPlatform.instance = DesktopVideoPlayer(VideoPlayerPlatform.instance);
  }

  static bool recoverable(Object error) {
    if (error is! PlatformException) return false;
    final message = '${error.message} ${error.details ?? ''}'.toLowerCase();
    return _hardwareDecoding.any(message.contains);
  }

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> dispose(int playerId) => _inner.dispose(playerId);

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) {
    final created = _inner.createWithOptions(options);
    WidgetsBinding.instance.scheduleFrame();
    return created;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) =>
      _inner.videoEventsFor(playerId).handleError((Object _) {}, test: (Object? error) => error != null && recoverable(error));

  @override
  Future<void> setLooping(int playerId, bool looping) => _inner.setLooping(playerId, looping);

  @override
  Future<void> play(int playerId) => _inner.play(playerId);

  @override
  Future<void> pause(int playerId) => _inner.pause(playerId);

  @override
  Future<void> setVolume(int playerId, double volume) => _inner.setVolume(playerId, volume);

  @override
  Future<void> seekTo(int playerId, Duration position) => _inner.seekTo(playerId, position);

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) => _inner.setPlaybackSpeed(playerId, speed);

  @override
  Future<Duration> getPosition(int playerId) => _inner.getPosition(playerId);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => _inner.buildViewWithOptions(options);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) => _inner.setMixWithOthers(mixWithOthers);

  @override
  Future<void> setWebOptions(int playerId, VideoPlayerWebOptions options) => _inner.setWebOptions(playerId, options);
}
