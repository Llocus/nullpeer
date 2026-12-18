import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/features/calls/widgets/screen_source_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class FakeSource extends DesktopCapturerSource {
  FakeSource(this.id, this.name, this.type);

  @override
  final String id;
  @override
  final String name;
  @override
  final SourceType type;
  @override
  Uint8List? get thumbnail => null;
  @override
  ThumbnailSize get thumbnailSize => ThumbnailSize(320, 180);
}

class LiveSource extends FakeSource {
  LiveSource() : super('s9', 'Screen 9', SourceType.Screen);

  final changes = StreamController<Uint8List>.broadcast(sync: true);
  Uint8List? image;

  @override
  Uint8List? get thumbnail => image;
  @override
  StreamController<Uint8List> get onThumbnailChanged => changes;
}

class Outcome {
  bool done = false;
  ScreenChoice? choice;
}

void main() {
  final sources = [FakeSource('s1', 'Screen 1', SourceType.Screen), FakeSource('w1', 'Browser', SourceType.Window), FakeSource('w2', ' ', SourceType.Window)];

  Future<Outcome> open(WidgetTester tester) async {
    final outcome = Outcome();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => pickScreenSource(context, sources).then((choice) {
              outcome
                ..done = true
                ..choice = choice;
            }),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return outcome;
  }

  testWidgets('a single screen is offered as the entire screen and can be shared', (tester) async {
    final outcome = await open(tester);
    expect(find.text('Entire screen'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('screen_source_share'))).onPressed, isNull);
    await tester.tap(find.text('Entire screen'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('screen_source_share')));
    await tester.pumpAndSettle();
    expect((outcome.done, outcome.choice?.source.id), (true, 's1'));
  });

  testWidgets('a window can be picked from its own tab and cancelling shares nothing', (tester) async {
    var outcome = await open(tester);
    await tester.tap(find.text('Windows (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Untitled window'), findsOneWidget);
    await tester.tap(find.text('Browser'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('screen_source_share')));
    await tester.pumpAndSettle();
    expect((outcome.done, outcome.choice?.source.id), (true, 'w1'));
    outcome = await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((outcome.done, outcome.choice?.source), (true, null));
  });

  testWidgets('where windows cannot be listed the system window chooser is offered in the windows tab', (tester) async {
    ScreenChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => pickScreenSource(context, [FakeSource('s1', 'Screen 1', SourceType.Screen), SystemWindowSource()]).then((value) => choice = value),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Windows (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a window…'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('screen_source_share')));
    await tester.pumpAndSettle();
    expect(choice?.source.id, SystemWindowSource.sourceId);
  });

  testWidgets('a window share offers only its own sound, all the sound or none, and remembers the choice', (tester) async {
    ScreenSourcePicker.windowSound = WindowSound.window;
    addTearDown(() => ScreenSourcePicker.windowSound = WindowSound.window);
    final choices = <ScreenChoice?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => pickScreenSource(context, sources, offerAudio: true, chooseWindowSound: true).then(choices.add),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Sharing the sound'), findsOneWidget);
    await tester.tap(find.text('Windows (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browser'));
    await tester.pump();
    expect(find.text('Only the window sound'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('screen_source_share')));
    await tester.pumpAndSettle();
    expect((choices.last?.audio, choices.last?.windowOnly), (true, true));

    for (final (label, expected) in [('All the sound', (true, false)), ('No sound', (false, false))]) {
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Windows (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browser'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('screen_source_window_sound')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('screen_source_share')));
      await tester.pumpAndSettle();
      expect((choices.last?.audio, choices.last?.windowOnly), expected);
    }
    expect(ScreenSourcePicker.windowSound, WindowSound.none);
  });

  testWidgets('a thumbnail that arrives later replaces the placeholder', (tester) async {
    final live = LiveSource();
    await tester.pumpWidget(MaterialApp(home: ScreenSourcePicker(sources: [live])));
    expect(find.byType(Image), findsNothing);
    live.image = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    live.changes.add(live.image!);
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('with only screens to offer there are no tabs', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ScreenSourcePicker(sources: [FakeSource('a', 'A', SourceType.Screen), FakeSource('b', 'B', SourceType.Screen)])));
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Screen 1'), findsOneWidget);
    expect(find.text('Screen 2'), findsOneWidget);
  });

  testWidgets('the sound of the share can be muted so others only see it, and the choice is remembered', (tester) async {
    ScreenSourcePicker.shareAudio = true;
    addTearDown(() => ScreenSourcePicker.shareAudio = true);
    ScreenChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) =>
              TextButton(onPressed: () => pickScreenSource(context, sources, offerAudio: true).then((value) => choice = value), child: const Text('go')),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Sharing the sound'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('screen_source_audio')));
    await tester.pump();
    expect(find.text('Sound muted: video only'), findsOneWidget);
    await tester.tap(find.text('Entire screen'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('screen_source_share')));
    await tester.pumpAndSettle();
    expect((choice?.source.id, choice?.audio), ('s1', false));

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Sound muted: video only'), findsOneWidget);
  });

  testWidgets('without system sound there is no sound switch', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('screen_source_audio')), findsNothing);
  });
}
