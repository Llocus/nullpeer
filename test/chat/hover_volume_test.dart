import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/widgets/media_player_card.dart';

void main() {
  Widget host() => MaterialApp(
    home: Scaffold(
      body: Center(
        child: HoverVolume(
          button: IconButton(key: const ValueKey('mute'), icon: const Icon(Icons.volume_up), onPressed: () {}),
          slider: Slider(key: const ValueKey('volume'), value: 0.5, onChanged: (_) {}),
        ),
      ),
    ),
  );

  double revealed(WidgetTester tester) => tester.widget<AnimatedAlign>(find.byType(AnimatedAlign)).widthFactor!;

  testWidgets('the volume slider stays hidden until the mouse is over the speaker', (tester) async {
    await tester.pumpWidget(host());
    expect(revealed(tester), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1, 1));
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('mute'))));
    await tester.pumpAndSettle();
    expect(revealed(tester), 1);
    await mouse.moveTo(const Offset(1, 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(revealed(tester), 0);
    await mouse.removePointer();
  });

  testWidgets('touching the speaker shows the slider for a moment', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byKey(const ValueKey('mute')));
    await tester.pump();
    expect(revealed(tester), 1);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(revealed(tester), 0);
  });
}
