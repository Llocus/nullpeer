import 'dart:convert';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/fullscreen_media_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

Attachment _photo(String id, String name) => Attachment(
  blobId: id.padRight(32, '0'),
  key: base64Encode(List.filled(32, 1)),
  digest: 'b' * 64,
  name: name,
  mime: 'image/png',
  size: 100,
  kind: AttachmentKind.image,
);

void main() {
  testWidgets('opens with a single photo and shows close button', (tester) async {
    final photos = [_photo('a', 'a.png')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => FullScreenMediaViewer.open(context, photos: photos),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fullscreen_media_scaffold')), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_close')), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_save')), findsOneWidget);
  });

  testWidgets('navigates between photos with chevron buttons and updates counter', (tester) async {
    final photos = [_photo('a', 'a.png'), _photo('b', 'b.png'), _photo('c', 'c.png')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => FullScreenMediaViewer.open(context, photos: photos, initialIndex: 0),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_prev')), findsNothing);
    expect(find.byKey(const ValueKey('fullscreen_media_next')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_prev')), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_next')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_next')));
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_next')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_prev')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('close button dismisses the viewer', (tester) async {
    final photos = [_photo('a', 'a.png')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => FullScreenMediaViewer.open(context, photos: photos),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fullscreen_media_scaffold')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fullscreen_media_scaffold')), findsNothing);
  });

  testWidgets('single photo shows no counter or chevrons', (tester) async {
    final photos = [_photo('a', 'a.png')];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => FullScreenMediaViewer.open(context, photos: photos),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fullscreen_media_counter')), findsNothing);
    expect(find.byKey(const ValueKey('fullscreen_media_prev')), findsNothing);
    expect(find.byKey(const ValueKey('fullscreen_media_next')), findsNothing);
  });
}
