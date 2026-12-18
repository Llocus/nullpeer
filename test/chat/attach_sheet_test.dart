import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/chat/services/gallery_source.dart';
import 'package:nullpeer/features/chat/widgets/attach_sheet.dart';
import 'package:nullpeer/features/chat/widgets/attachments.dart';

import 'media_gallery_test.dart' show FakeGallerySource, FakeItem;

void main() {
  testWidgets('shows the actions and the recent media together, and sends the selected ones in order', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final source = FakeGallerySource(
      items: [
        FakeItem('a', source: File('/a.jpg')),
        FakeItem('b', isVideo: true, source: File('/b.mp4')),
        FakeItem('c', source: File('/c.jpg')),
      ],
    );
    AttachPick? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await AttachSheet.open(context, source: source),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('attach_document')), findsOneWidget);
    expect(find.byKey(const ValueKey('attach_poll')), findsOneWidget);
    expect(find.byKey(const ValueKey('attach_sheet_camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('attach_sheet_send')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('attach_sheet_item_c')));
    await tester.tap(find.byKey(const ValueKey('attach_sheet_item_a')));
    await tester.pump();
    expect(find.text('Send (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('attach_sheet_send')));
    await tester.pumpAndSettle();
    expect(result?.files.map((file) => file.path), ['/c.jpg', '/a.jpg']);
  });

  testWidgets('an action or the camera closes the panel with that choice', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final source = FakeGallerySource(items: [FakeItem('a')]);
    AttachPick? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await AttachSheet.open(context, source: source),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attach_location')));
    await tester.pumpAndSettle();
    expect(result?.source, AttachmentSource.location);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attach_sheet_camera')));
    await tester.pumpAndSettle();
    expect(result?.source, AttachmentSource.camera);
  });

  testWidgets('without gallery access it still offers the camera and the settings', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final source = FakeGallerySource(access: GalleryAccess.denied);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AttachSheet.open(context, source: source),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('attach_sheet_camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('attach_sheet_allow')), findsOneWidget);
  });
}
