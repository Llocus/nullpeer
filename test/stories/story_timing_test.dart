import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/stories/widgets/story_viewer.dart';

void main() {
  test('a photo story stays up long enough to look at, and longer when it has a caption', () {
    expect(StoryViewer.imageDuration(''), const Duration(seconds: 8));
    expect(StoryViewer.imageDuration('Olha que lindo esse lugar').inMilliseconds, greaterThan(9000));
    expect(StoryViewer.imageDuration('x' * 500), const Duration(seconds: 15));
  });

  testWidgets('a story keeps its full time on phones that turn animations off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final clock = StoryViewer.clock(const TestVSync())..duration = const Duration(seconds: 8);
    addTearDown(clock.dispose);
    clock.forward();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(clock.value, closeTo(0.5, 0.01));
    await tester.pump(const Duration(seconds: 4, milliseconds: 100));
    expect(clock.isCompleted, isTrue);
  });
}
