import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/media/services/download_queue_service.dart';

void main() {
  group('DownloadQueue', () {
    test('limits concurrent large downloads to the configured limit', () async {
      final queue = DownloadQueue(limit: 2);
      final started = <String>[];
      final done = <String>[];

      Future<void> make(String id) async {
        started.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        done.add(id);
      }

      final futures = [
        queue.enqueue(id: 'a', title: 'a', type: 'video', start: () => make('a'), sizeBytes: 100 * 1024 * 1024),
        queue.enqueue(id: 'b', title: 'b', type: 'video', start: () => make('b'), sizeBytes: 100 * 1024 * 1024),
        queue.enqueue(id: 'c', title: 'c', type: 'video', start: () => make('c'), sizeBytes: 100 * 1024 * 1024),
      ];

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(started, ['a', 'b']);
      expect(done, isEmpty);

      await Future.wait(futures);
      expect(done, ['a', 'b', 'c']);
      expect(queue.items.every((i) => i.state == DownloadState.done), isTrue);
    });

    test('small files get their own lane and do not block large downloads', () async {
      final queue = DownloadQueue(limit: 1);
      final started = <String>[];

      Future<void> make(String id) async {
        started.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      final futures = [
        queue.enqueue(id: 'big', title: 'big', type: 'video', start: () => make('big'), sizeBytes: 100 * 1024 * 1024),
        queue.enqueue(id: 'small', title: 'small', type: 'image', start: () => make('small'), sizeBytes: 1024),
      ];

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(started, containsAll(['big', 'small']));

      await Future.wait(futures);
    });

    test('urgent items jump the queue', () async {
      final queue = DownloadQueue(limit: 1);
      final started = <String>[];

      Future<void> make(String id) async {
        started.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      final f1 = queue.enqueue(id: 'a', title: 'a', type: 'video', start: () => make('a'), sizeBytes: 100 * 1024 * 1024);
      final f2 = queue.enqueue(id: 'b', title: 'b', type: 'video', start: () => make('b'), sizeBytes: 100 * 1024 * 1024);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(started, ['a']);

      queue.promote('b');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(started, containsAll(['a', 'b']));

      await Future.wait([f1, f2]);
    });

    test('cancel stops a waiting item', () async {
      final queue = DownloadQueue(limit: 1);
      var started = false;

      final f1 = queue.enqueue(
        id: 'a',
        title: 'a',
        type: 'video',
        start: () async {
          started = true;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        },
        sizeBytes: 100 * 1024 * 1024,
      );

      unawaited(
        queue.enqueue(
          id: 'b',
          title: 'b',
          type: 'video',
          start: () async {
            started = true;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          },
          sizeBytes: 100 * 1024 * 1024,
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 5));
      queue.cancel('b');
      expect(queue.byId('b')?.state, DownloadState.cancelled);

      await f1;
      expect(started, isTrue);
    });

    test('pauseAll cancels active downloads and resumeAll re-queues them', () async {
      final queue = DownloadQueue(limit: 2);
      var started = 0;

      Future<void> make() async {
        started++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      unawaited(queue.enqueue(id: 'a', title: 'a', type: 'video', start: make, sizeBytes: 100 * 1024 * 1024));
      unawaited(queue.enqueue(id: 'b', title: 'b', type: 'video', start: make, sizeBytes: 100 * 1024 * 1024));

      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(started, 2);

      queue.pauseAll();
      expect(queue.paused, isTrue);
      expect(queue.byId('a')?.state, DownloadState.cancelled);

      queue.resumeAll();
      expect(queue.paused, isFalse);
      expect(queue.byId('a')?.state, DownloadState.downloading);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(started, 4);
    });

    test('stuck downloads are cancelled after the timeout', () async {
      final queue = DownloadQueue(limit: 1, stuckTimeout: const Duration(milliseconds: 50));
      var stuckCalled = false;

      final f = queue.enqueue(
        id: 'a',
        title: 'a',
        type: 'video',
        start: () => Future<void>.delayed(const Duration(seconds: 5)),
        sizeBytes: 100 * 1024 * 1024,
        onStuck: () => stuckCalled = true,
      );

      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(stuckCalled, isTrue);
      expect(queue.byId('a')?.state, DownloadState.cancelled);

      await f;
    });

    test('limit can be changed at runtime', () async {
      final queue = DownloadQueue(limit: 1);
      final started = <String>[];

      Future<void> make(String id) async {
        started.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      final f1 = queue.enqueue(id: 'a', title: 'a', type: 'video', start: () => make('a'), sizeBytes: 100 * 1024 * 1024);
      final f2 = queue.enqueue(id: 'b', title: 'b', type: 'video', start: () => make('b'), sizeBytes: 100 * 1024 * 1024);
      final f3 = queue.enqueue(id: 'c', title: 'c', type: 'video', start: () => make('c'), sizeBytes: 100 * 1024 * 1024);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(started, ['a']);

      queue.limit = 2;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(started, containsAll(['a', 'b']));

      await Future.wait([f1, f2, f3]);
    });

    test('enqueue returns the same future for duplicate active ids', () async {
      final queue = DownloadQueue(limit: 1);
      var started = 0;

      Future<void> make() async {
        started++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      final f1 = queue.enqueue(id: 'a', title: 'a', type: 'video', start: make, sizeBytes: 100 * 1024 * 1024);
      final f2 = queue.enqueue(id: 'a', title: 'a', type: 'video', start: make, sizeBytes: 100 * 1024 * 1024);

      expect(identical(f1, f2), isTrue);
      await f1;
      expect(started, 1);
    });
  });
}
