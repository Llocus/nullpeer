import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nullpeer/core/storage/json_store.dart';
import 'package:nullpeer/core/video/video_shrink.dart';
import 'package:nullpeer/features/chat/models/chat_message.dart';
import 'package:nullpeer/features/chat/providers/outgoing_media.dart';
import 'package:nullpeer/features/chat/services/media_service.dart';
import 'package:nullpeer/features/chat/services/photo_shrink.dart';

class FakeShrink extends VideoShrink {
  FakeShrink(this.output);

  final String? output;
  final inputs = <String>[];
  final cancelled = <String>[];
  Completer<void>? hold;

  @override
  Future<String?> compress(String input, {void Function(double progress)? onProgress, Future<void>? cancel}) async {
    inputs.add(input);
    unawaited(cancel?.then((_) => cancelled.add(input)));
    onProgress?.call(0.5);
    await hold?.future;
    return output;
  }

  @override
  Future<Map<String, Object?>?> probe(String path, {required int side, required int limit}) async => null;
}

void main() {
  late Directory folder;
  late ProviderContainer container;
  late OutgoingMediaController controller;
  late List<(String, PreparedFile, String, bool)> sent;
  Completer<void>? gate;
  Object? failure;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('outgoing');
    container = ProviderContainer();
    controller = container.read(outgoingMediaProvider.notifier);
    sent = [];
    gate = null;
    failure = null;
    controller.sender = (peerId, file, {String caption = '', ReplyReference? replyTo, bool viewOnce = false}) async {
      await gate?.future;
      final error = failure;
      if (error != null) throw error;
      sent.add((peerId, file, caption, viewOnce));
    };
  });

  tearDown(() {
    container.dispose();
    folder.deleteSync(recursive: true);
  });

  XFile photo(String name, {int width = 3200, int height = 2400}) {
    final file = File('${folder.path}/$name')..writeAsBytesSync(img.encodeJpg(img.Image(width: width, height: height)..clear(img.ColorRgb8(90, 60, 30))));
    return XFile(file.path, name: name);
  }

  Future<void> settle() async {
    for (var round = 0; round < 200 && (container.read(outgoingMediaProvider)['bob']?.any((item) => item.stage != OutgoingStage.failed) ?? false); round++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('photos show up at once and leave the queue once sent, smaller and in order', () async {
    gate = Completer<void>();
    controller.send('bob', [photo('a.jpg'), photo('b.jpg')], caption: 'trip');
    final pending = container.read(outgoingMediaProvider)['bob']!;
    expect(pending.map((item) => item.name), ['a.jpg', 'b.jpg']);
    expect(pending.every((item) => item.isImage), isTrue);
    gate!.complete();
    await settle();
    expect(container.read(outgoingMediaProvider)['bob'], isNull);
    expect(sent.map((entry) => entry.$2.width), [PhotoShrink.compactSide, PhotoShrink.compactSide]);
    expect(sent.map((entry) => entry.$3), ['', 'trip']);
  });

  test('HD keeps the full size', () async {
    controller.send('bob', [photo('a.jpg')], quality: MediaQuality.original);
    await settle();
    expect((sent.single.$2.width, sent.single.$2.height), (3200, 2400));
  });

  test('a failed send stays visible until retried or discarded', () async {
    failure = Exception('offline');
    controller.send('bob', [photo('a.jpg')]);
    await settle();
    final failed = container.read(outgoingMediaProvider)['bob']!.single;
    expect(failed.stage, OutgoingStage.failed);
    failure = null;
    controller.retry(failed.id);
    await settle();
    expect(container.read(outgoingMediaProvider)['bob'], isNull);
    expect(sent, hasLength(1));

    failure = Exception('offline');
    controller.send('bob', [photo('c.jpg')]);
    await settle();
    controller.dismiss(container.read(outgoingMediaProvider)['bob']!.single.id);
    expect(container.read(outgoingMediaProvider)['bob'], isNull);
  });

  test('picking more than ten files sends them all', () async {
    controller.send('bob', [for (var index = 0; index < 14; index++) photo('many$index.jpg', width: 40, height: 40)]);
    await settle();
    expect(sent, hasLength(14));
  });

  test('media left behind when the app closes is sent on the next start, and only once by itself', () async {
    final store = MemoryJsonStore();
    await controller.resume('me', store);
    gate = Completer<void>();
    controller.send('bob', [photo('kept.jpg', width: 40, height: 40)], caption: 'look');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(store.stored['jobs'], hasLength(1));

    final second = ProviderContainer();
    addTearDown(second.dispose);
    final arrived = <String>[];
    final next = second.read(outgoingMediaProvider.notifier)
      ..sender = (peerId, file, {String caption = '', ReplyReference? replyTo, bool viewOnce = false}) async => arrived.add('$peerId $caption');
    final snapshot = MemoryJsonStore()..stored = store.stored;
    await next.resume('me', snapshot);
    await next.resume('me', snapshot);
    for (var round = 0; round < 100 && arrived.isEmpty; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(arrived, ['bob look']);
    expect(snapshot.stored['jobs'], isEmpty);

    final third = ProviderContainer();
    addTearDown(third.dispose);
    final jobs = [
      for (final job in store.stored['jobs'] as List) {...job as Map<String, dynamic>, 'resumed': 1},
    ];
    await third.read(outgoingMediaProvider.notifier).resume('me', MemoryJsonStore()..stored = {'jobs': jobs});
    expect(third.read(outgoingMediaProvider)['bob']!.single.stage, OutgoingStage.failed);
    gate!.complete();
    await settle();
  });

  test('videos are compressed unless HD is chosen, and the compressed copy is removed afterwards', () async {
    final original = File('${folder.path}/clip.mp4')..writeAsBytesSync(List.filled(4 << 20, 7));
    final compact = File('${folder.path}/compact.mp4')..writeAsBytesSync(List.filled(1 << 20, 9));
    final shrink = FakeShrink(compact.path);
    controller.videoShrink = shrink;
    controller.send('bob', [XFile(original.path, name: 'clip.mp4')]);
    await settle();
    expect(shrink.inputs, [original.path]);
    expect(sent.single.$2.length, 1 << 20);
    expect(compact.existsSync(), isFalse);

    controller.send('bob', [XFile(original.path, name: 'clip.mp4')], quality: MediaQuality.original);
    await settle();
    expect(shrink.inputs, hasLength(1));
    expect(sent.last.$2.length, 4 << 20);
    expect(original.existsSync(), isTrue);
  });

  test('a video of any size is sent, compressed when possible and whole when not', () async {
    final original = File('${folder.path}/long.mp4');
    original.openSync(mode: FileMode.write)
      ..setPositionSync(600 << 20)
      ..writeByteSync(1)
      ..closeSync();
    final compact = File('${folder.path}/small.mp4')..writeAsBytesSync(List.filled(2 << 20, 3));
    controller.videoShrink = FakeShrink(compact.path);
    controller.send('bob', [XFile(original.path, name: 'long.mp4')]);
    await settle();
    expect(sent.single.$2.length, 2 << 20);

    controller.videoShrink = FakeShrink(null);
    controller.send('bob', [XFile(original.path, name: 'long.mp4')]);
    await settle();
    expect(sent.last.$2.length, (600 << 20) + 1);
    expect(sent.last.$2.bytes, isEmpty);
  });

  test('a video picked ahead of sending is compressed once and that copy is sent', () async {
    final original = File('${folder.path}/early.mp4')..writeAsBytesSync(List.filled(4 << 20, 7));
    final compact = File('${folder.path}/early-compact.mp4')..writeAsBytesSync(List.filled(1 << 20, 9));
    final shrink = FakeShrink(compact.path)..hold = Completer<void>();
    controller.videoShrink = shrink;
    final file = XFile(original.path, name: 'early.mp4');
    controller.warm(file);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(shrink.inputs, [original.path]);
    controller.keepWarm([original.path]);
    controller.send('bob', [file]);
    shrink.hold!.complete();
    await settle();
    expect(shrink.inputs, hasLength(1));
    expect(sent.single.$2.length, 1 << 20);
    for (var round = 0; round < 100 && compact.existsSync(); round++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(compact.existsSync(), isFalse);
  });

  test('a video unpicked before sending is cancelled and its copy removed', () async {
    final original = File('${folder.path}/dropped.mp4')..writeAsBytesSync(List.filled(4 << 20, 7));
    final compact = File('${folder.path}/dropped-compact.mp4')..writeAsBytesSync(List.filled(1 << 20, 9));
    final shrink = FakeShrink(compact.path)..hold = Completer<void>();
    controller.videoShrink = shrink;
    controller.warm(XFile(original.path, name: 'dropped.mp4'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    controller.keepWarm(const []);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(shrink.cancelled, [original.path]);
    shrink.hold!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(compact.existsSync(), isFalse);
    expect(original.existsSync(), isTrue);
  });

  test('photos picked ahead are reused, and HD after a compact warm-up still sends full size', () async {
    final first = photo('early.jpg');
    controller.warm(first);
    controller.keepWarm([first.path]);
    controller.send('bob', [first]);
    await settle();
    expect(sent.single.$2.width, PhotoShrink.compactSide);

    final second = photo('switch.jpg');
    controller.warm(second);
    controller.keepWarm([second.path], quality: MediaQuality.original);
    controller.send('bob', [second], quality: MediaQuality.original);
    await settle();
    expect((sent.last.$2.width, sent.last.$2.height), (3200, 2400));
  });

  test('many photos are prepared side by side and still arrive in the order picked', () async {
    controller.send('bob', [for (var index = 0; index < 7; index++) photo('p$index.jpg', width: 2000, height: 1000 + index * 100)]);
    await settle();
    expect(sent.map((entry) => entry.$2.height), [for (var index = 0; index < 7; index++) (1000 + index * 100) * 4 ~/ 5]);
  });
}
