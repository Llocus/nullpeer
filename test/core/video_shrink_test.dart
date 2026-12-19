import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/audio/media_effects.dart';
import 'package:nullpeer/core/video/mpv_encoder.dart';
import 'package:nullpeer/core/video/video_shrink.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class FakeFolders extends PathProviderPlatform with MockPlatformInterfaceMixin {
  FakeFolders(this.root);

  final String root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shrink');
    PathProviderPlatform.instance = FakeFolders(root.path);
  });

  tearDown(() => root.delete(recursive: true));

  test('a phone video becomes a much smaller 720p copy that still plays, with its thumbnail', () async {
    if (!MpvEncoder.available || !await mediaEffectsAvailable()) {
      markTestSkipped('libmpv or ffmpeg is not installed');
      return;
    }
    final input = '${root.path}/phone.mp4';
    final made = await Process.run('ffmpeg', [
      '-loglevel',
      'error',
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc2=size=1080x1920:rate=30,noise=alls=30:allf=t',
      '-f',
      'lavfi',
      '-i',
      'sine=f=440',
      '-t',
      '6',
      '-c:v',
      'libx264',
      '-b:v',
      '12M',
      '-c:a',
      'aac',
      '-shortest',
      '-metadata',
      'location=+12.3456-045.6789/',
      input,
    ]);
    if (made.exitCode != 0) {
      markTestSkipped('ffmpeg cannot encode H.264 here');
      return;
    }
    final progress = <double>[];
    final output = await const VideoShrink().compress(input, onProgress: progress.add);
    expect(output, isNotNull);
    expect(File(output!).lengthSync(), lessThan(File(input).lengthSync() ~/ 3));
    expect(progress, isNotEmpty);
    expect(progress.last, 1);
    final details = await const VideoShrink().probe(output, side: 320, limit: 24000);
    expect((details!['width'], details['height']), (720, 1280));
    expect(details['durationMs'] as int, closeTo(6000, 200));
    expect(details['jpeg'], isNotNull);
    final info = await Process.run('ffmpeg', ['-hide_banner', '-i', output]);
    expect('${info.stderr}', isNot(contains('location')));
    expect('${info.stderr}', contains('Audio: aac'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('small or already light videos are left alone', () async {
    final input = File('${root.path}/tiny.mp4')..writeAsBytesSync(List.filled(1 << 20, 1));
    expect(await const VideoShrink().compress(input.path), isNull);
    expect(await const VideoShrink().compress('${root.path}/missing.mp4'), isNull);
  });
}
