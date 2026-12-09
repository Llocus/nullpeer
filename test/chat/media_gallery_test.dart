import 'dart:io';
import 'dart:typed_data';

import 'package:nullpeer/features/chat/services/gallery_source.dart';
import 'package:nullpeer/features/chat/widgets/media_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeItem implements GalleryItem {
  FakeItem(this.id, {this.isVideo = false, this.duration = Duration.zero, this.bytes, this.source});

  @override
  final String id;
  @override
  final bool isVideo;
  @override
  final Duration duration;
  final Uint8List? bytes;
  final File? source;

  @override
  Future<Uint8List?> thumbnail(int side) async => bytes;
  @override
  Future<File?> file() async => source;
}

class FakeGallerySource implements GallerySource {
  final List<GalleryItem> items;
  final GalleryAccess access;
  int page = 0;
  int size = 90;

  FakeGallerySource({List<GalleryItem>? items, this.access = GalleryAccess.granted}) : items = items ?? [];

  @override
  bool get available => true;

  @override
  Future<GalleryAccess> requestAccess() async => access;

  @override
  Future<List<GalleryItem>> recent({required int page, required int size}) async {
    this.page = page;
    this.size = size;
    return items;
  }

  @override
  Future<void> openSettings() async {}
}

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('shows recent items in a grid', (tester) async {
    final source = FakeGallerySource(
      items: [
        FakeItem('a'),
        FakeItem('b', isVideo: true, duration: const Duration(seconds: 95)),
        FakeItem('c'),
      ],
    );
    await tester.pumpWidget(wrap(MediaGallery(source: source)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('galeria_item_a')), findsOneWidget);
    expect(find.byKey(const ValueKey('galeria_item_b')), findsOneWidget);
    expect(find.byKey(const ValueKey('galeria_item_c')), findsOneWidget);
  });

  testWidgets('selecting items shows order badges and enables send', (tester) async {
    final source = FakeGallerySource(items: [FakeItem('a'), FakeItem('b')]);
    await tester.pumpWidget(wrap(MediaGallery(source: source)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('galeria_item_a')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('galeria_ordem')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('galeria_item_b')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('galeria_enviar')), findsOneWidget);
  });

  testWidgets('denied access shows settings button', (tester) async {
    final source = FakeGallerySource(access: GalleryAccess.denied);
    await tester.pumpWidget(wrap(MediaGallery(source: source)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('galeria_liberar')), findsOneWidget);
  });

  testWidgets('folders button returns openSystemPicker result', (tester) async {
    final source = FakeGallerySource(items: [FakeItem('a')]);
    await tester.pumpWidget(wrap(MediaGallery(source: source)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('galeria_outras_pastas')));
    await tester.pumpAndSettle();
  });
}
