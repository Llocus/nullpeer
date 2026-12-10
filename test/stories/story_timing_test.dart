import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/stories/widgets/story_viewer.dart';

void main() {
  test('a photo story stays up long enough to look at, and longer when it has a caption', () {
    expect(StoryViewer.imageDuration(''), const Duration(seconds: 8));
    expect(StoryViewer.imageDuration('Olha que lindo esse lugar').inMilliseconds, greaterThan(9000));
    expect(StoryViewer.imageDuration('x' * 500), const Duration(seconds: 15));
  });
}
