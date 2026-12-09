import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/features/calls/widgets/screen_self_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class FakeTrack extends Fake implements MediaStreamTrack {}

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  testWidgets('your own shared screen stays frozen while NullPeer is in front and refreshes in the background', (tester) async {
    var captures = 0;
    Future<Uint8List?> capture() async {
      captures++;
      return _png;
    }

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: ScreenSelfView(track: FakeTrack(), capture: capture, refreshEvery: const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    expect(captures, 1);
    expect(find.byType(Image), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(captures, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    final leaving = captures;
    expect(leaving, greaterThan(1));
    await tester.pump(const Duration(seconds: 3));
    expect(captures, greaterThanOrEqualTo(leaving + 2));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    final back = captures;
    await tester.pump(const Duration(seconds: 3));
    expect(captures, back);
  });

  testWidgets('a small tile shows a short badge instead of covering the preview with text', (tester) async {
    Future<Uint8List?> capture() async => _png;
    Future<void> sized(double width) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: width * 0.6,
            child: ScreenSelfView(track: FakeTrack(), capture: capture),
          ),
        ),
      ),
    );
    await sized(110);
    await tester.pump();
    expect(find.byKey(const ValueKey('screen_self_view_badge')), findsOneWidget);
    expect(find.text('Preview paused'), findsOneWidget);
    await sized(600);
    await tester.pump();
    expect(find.byKey(const ValueKey('screen_self_view_note')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
