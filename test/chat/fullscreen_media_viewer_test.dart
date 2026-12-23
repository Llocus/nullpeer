import 'dart:convert';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/widgets/attachments.dart';
import 'package:nullpeer/features/chat/widgets/conversation_gallery.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/fullscreen_media_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<void> _openViewer(WidgetTester tester, List<Attachment> photos, {int initialIndex = 0}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => FullScreenMediaViewer.open(context, photos: photos, initialIndex: initialIndex),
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
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a single photo in a chat opens the gallery with every photo of the conversation', (tester) async {
    final photos = [_photo('a', 'a.png'), _photo('b', 'b.png'), _photo('c', 'c.png')];
    final messages = [
      for (final (index, photo) in photos.indexed)
        ChatMessage(id: 'm$index', text: index == 1 ? 'caption' : '', sentAt: index, senderId: 'me', status: DeliveryStatus.sent, attachment: photo),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [for (final p in photos) attachmentBytesProvider(BlobRequest(p, const [])).overrideWith((ref) async => _png)],
        child: MaterialApp(
          home: Scaffold(
            body: ConversationGallery(
              messages: messages,
              holdersOf: (_) => const [],
              child: Builder(
                builder: (context) => TextButton(onPressed: () => openPhoto(context, photos[1], _png), child: const Text('open')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('shows the media strip by default and jumps to a tapped thumbnail', (tester) async {
    final photos = [
      for (final id in ['a', 'b', 'c', 'd', 'e']) _photo(id, '$id.png'),
    ];
    await _openViewer(tester, photos);

    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('fullscreen_media_thumb_4')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_thumb_3')));
    await tester.pumpAndSettle();
    expect(find.text('4 / 5'), findsOneWidget);
    expect(find.text('d.png'), findsOneWidget);
  });

  testWidgets('the photo stays clear of the bars and uses the room of a hidden strip', (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _openViewer(tester, [_photo('a', 'a.png'), _photo('b', 'b.png')]);
    Rect room() => tester.getRect(find.ancestor(of: find.byKey(const ValueKey('image_viewer_image')), matching: find.byType(Center)).first);
    final strip = tester.getRect(find.byKey(const ValueKey('fullscreen_media_strip')));
    final close = tester.getRect(find.byKey(const ValueKey('fullscreen_media_close')));
    expect(room().bottom, lessThanOrEqualTo(strip.top));
    expect(room().top, greaterThanOrEqualTo(close.bottom));
    expect(room().right, lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('fullscreen_media_next'))).left));

    final before = room().height;
    await tester.tap(find.byKey(const ValueKey('fullscreen_media_strip_toggle')));
    await tester.pumpAndSettle();
    expect(room().height, greaterThan(before));
  });

  testWidgets('hides the media strip and remembers the choice', (tester) async {
    final photos = [_photo('a', 'a.png'), _photo('b', 'b.png')];
    await _openViewer(tester, photos);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_strip_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('nullpeer.media_strip_visible'), isFalse);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_strip_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsOneWidget);
  });

  testWidgets('shows videos in the strip and as a player page', (tester) async {
    final video = Attachment(
      blobId: 'v'.padRight(32, '0'),
      key: base64Encode(List.filled(32, 1)),
      digest: 'b' * 64,
      name: 'clip.mp4',
      mime: 'video/mp4',
      size: 100,
      kind: AttachmentKind.file,
    );
    await _openViewer(tester, [_photo('a', 'a.png'), video], initialIndex: 1);

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byKey(ValueKey('fullscreen_media_video_${video.blobId}')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('fullscreen_media_thumb_1')), matching: find.byIcon(Icons.play_circle_fill_rounded)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fullscreen_media_thumb_0')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('keeps the current item centred in the strip, even the last one', (tester) async {
    final photos = [for (var i = 0; i < 20; i++) _photo('p${i.toString().padLeft(2, 'x')}', 'p$i.png')];
    await _openViewer(tester, photos, initialIndex: 19);

    final strip = tester.getCenter(find.byKey(const ValueKey('fullscreen_media_strip')));
    final last = tester.getCenter(find.byKey(const ValueKey('fullscreen_media_thumb_19')));
    expect((last.dx - strip.dx).abs(), lessThan(1));
  });

  testWidgets('leaving or reaching either end keeps the strip where the current item is', (tester) async {
    await _openViewer(tester, [for (var i = 0; i < 60; i++) _photo('p${i + 100}', '$i.png')], initialIndex: 59);
    Future<void> tapThumb(int index) async {
      await tester.tap(find.byKey(ValueKey('fullscreen_media_thumb_$index')));
      await tester.pumpAndSettle();
      final strip = tester.getCenter(find.byKey(const ValueKey('fullscreen_media_strip')));
      final thumb = tester.getCenter(find.byKey(ValueKey('fullscreen_media_thumb_$index')));
      expect((thumb.dx - strip.dx).abs(), lessThan(1), reason: 'item $index');
    }

    for (final index in [58, 59, 56, 59]) {
      await tapThumb(index);
    }
  });

  testWidgets('does not show the strip for a single photo', (tester) async {
    await _openViewer(tester, [_photo('a', 'a.png')]);
    expect(find.byKey(const ValueKey('fullscreen_media_strip')), findsNothing);
    expect(find.byKey(const ValueKey('fullscreen_media_strip_toggle')), findsNothing);
  });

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
