import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/features/chat/widgets/tap_away_image.dart';

void main() {
  testWidgets('tapping the dark area around a full screen image closes it, tapping the image does not', (tester) async {
    final bytes = img.encodePng(img.Image(width: 100, height: 100));
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: TapAwayImage(bytes: bytes, onDismiss: () => closed++),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(MemoryImage(bytes), tester.element(find.byType(TapAwayImage))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('image_viewer_image')));
    await tester.pump();
    expect(closed, 0);
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(closed, 1);
  });
}
