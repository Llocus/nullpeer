import 'package:flutter_test/flutter_test.dart';

import '../../tool/release/plan.dart';

void main() {
  const full = ShippedRelease(version: '0.0.2', build: 7, flutter: '3.50.1', full: true);
  const patch = ShippedRelease(version: '0.0.2', build: 9, flutter: '3.50.1', full: false);

  ReleasePlan plan(
    List<String> sinceFull, {
    List<String>? sinceShipped,
    String version = '0.0.2',
    String flutter = '3.50.1',
    ShippedRelease? lastFull = full,
    ShippedRelease? lastShipped = full,
    int build = 7,
    int published = 0,
    bool force = false,
  }) => planRelease(
    version: version,
    flutter: flutter,
    lastFull: lastFull,
    lastShipped: lastShipped,
    changedSinceFull: sinceFull,
    changedSinceShipped: sinceShipped ?? sinceFull,
    publishedBuild: build,
    publishedPatch: published,
    forceFull: force,
  );

  test('reads shipped releases back from their tags', () {
    final shipped = [
      ShippedRelease.fromTag('release/0.0.1+3', ShippedRelease.messageFor(ReleaseMode.full, '3.49.0')),
      ShippedRelease.fromTag('release/0.0.2+7', ShippedRelease.messageFor(ReleaseMode.full, '3.50.1')),
      ShippedRelease.fromTag('release/0.0.2+9', ShippedRelease.messageFor(ReleaseMode.patch, '3.50.1')),
      ShippedRelease.fromTag('v0.0.2', ''),
    ].whereType<ShippedRelease>().toList();
    expect(shipped, hasLength(3));
    expect(ShippedRelease.latest(shipped, fullOnly: true)!.tag, 'release/0.0.2+7');
    expect(ShippedRelease.latest(shipped, fullOnly: true)!.flutter, '3.50.1');
    expect(ShippedRelease.latest(shipped)!.full, isFalse);
    expect(ShippedRelease.latest(shipped)!.build, 9);
  });

  test('the first release is always full', () {
    final first = plan(['lib/main.dart'], lastFull: null, lastShipped: null, build: 1);
    expect(first.mode, ReleaseMode.full);
    expect(first.build, 2);
  });

  test('documentation, tests and CI changes ship nothing', () {
    expect(plan(['README.md', 'LICENSE.md', 'test/core/core_test.dart', '.github/workflows/release.yml', 'tool/ci_defines.sh']).mode, ReleaseMode.none);
  });

  test('Dart-only changes become a code push on top of the last full build', () {
    final push = plan(['lib/features/chat/widgets/chat_area.dart', 'README.md'], lastShipped: patch, build: 9, published: 2);
    expect(push.mode, ReleaseMode.patch);
    expect(push.nativeBuild, 7);
    expect(push.patch, 3);
    expect(push.build, 10);
  });

  test('a code push already shipped is not sent again', () {
    final again = plan(['lib/main.dart'], sinceShipped: ['README.md'], lastShipped: patch, build: 9, published: 1);
    expect(again.mode, ReleaseMode.none);
    expect(again.reason, contains('release/0.0.2+9'));
  });

  test('anything outside the Dart code needs a full release', () {
    for (final path in [
      'pubspec.yaml',
      'pubspec.lock',
      'android/app/build.gradle',
      'linux/runner/my_application.cc',
      'assets/images/logo.svg',
      'lib/l10n/strings.json',
      'web/index.html',
    ]) {
      final release = plan(['lib/main.dart', path]);
      expect(release.mode, ReleaseMode.full, reason: path);
      expect(release.build, 8);
      expect(release.nativeBuild, 8);
    }
  });

  test('native changes since the last full build still force a full release after a code push', () {
    expect(plan(['android/app/build.gradle', 'lib/main.dart'], sinceShipped: ['lib/main.dart'], lastShipped: patch, build: 9).mode, ReleaseMode.full);
  });

  test('a new version or a new Flutter needs a full release', () {
    expect(plan(['lib/main.dart'], version: '0.0.3').mode, ReleaseMode.full);
    expect(plan(['lib/main.dart'], flutter: '3.51.0').mode, ReleaseMode.full);
  });

  test('a full release can be forced', () {
    expect(plan(['README.md'], force: true).mode, ReleaseMode.full);
  });

  test('the build starts again at 1 for a new version and grows within the same version', () {
    final next = plan(['android/app/build.gradle.kts'], version: '0.0.3', lastShipped: patch, build: 0);
    expect((next.mode, next.build, next.nativeBuild), (ReleaseMode.full, 1, 1));
    const shipped = ShippedRelease(version: '0.0.3', build: 1, flutter: '3.50.1', full: true);
    final again = plan(['android/app/build.gradle.kts'], version: '0.0.3', lastFull: shipped, lastShipped: shipped, build: 1);
    expect((again.mode, again.build), (ReleaseMode.full, 2));
    expect(plan(['lib/main.dart'], lastShipped: patch, build: 9, published: 2).build, 10);
  });

  test('the Android version code keeps growing even when the build starts again', () {
    expect(androidVersionCode('0.0.2', 18), lessThan(androidVersionCode('0.0.3', 1)));
    expect(androidVersionCode('0.0.3', 1), lessThan(androidVersionCode('0.0.3', 2)));
    expect(androidVersionCode('0.0.9', 999), lessThan(androidVersionCode('0.1.0', 1)));
    expect(androidVersionCode('0.0.3', 1) % 1000, 1);
    expect(plan(['android/app/build.gradle.kts'], version: '0.0.3', build: 0).outputs['android_build'], '${androidVersionCode('0.0.3', 1)}');
  });
}
