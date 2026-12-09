import 'package:nullpeer/core/platform/minimal_background_mode.dart';
import 'package:nullpeer/features/media/services/download_queue_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    MinimalBackgroundMode.resetForTesting();
    DownloadQueue.instance.resumeAll();
  });

  tearDown(() {
    MinimalBackgroundMode.resetForTesting();
    DownloadQueue.instance.resumeAll();
  });

  group('MinimalBackgroundMode', () {
    test('enter invokes registered close callbacks and pauses downloads', () async {
      var closed = false;
      void onClose() {
        closed = true;
      }

      MinimalBackgroundMode.registerOnClose(onClose);

      expect(MinimalBackgroundMode.active, isFalse);
      expect(DownloadQueue.instance.paused, isFalse);

      await MinimalBackgroundMode.enter();

      expect(MinimalBackgroundMode.active, isTrue);
      expect(closed, isTrue);
      expect(DownloadQueue.instance.paused, isTrue);
    });

    test('exit resets active state, invokes resume callbacks and resumes downloads', () async {
      var resumed = false;
      void onResume() {
        resumed = true;
      }

      MinimalBackgroundMode.registerOnResume(onResume);
      await MinimalBackgroundMode.enter();
      expect(DownloadQueue.instance.paused, isTrue);

      MinimalBackgroundMode.exit();

      expect(MinimalBackgroundMode.active, isFalse);
      expect(resumed, isTrue);
      expect(DownloadQueue.instance.paused, isFalse);
    });

    test('unregistering callbacks prevents them from being called', () async {
      var called = false;
      void callback() {
        called = true;
      }

      MinimalBackgroundMode.registerOnClose(callback);
      MinimalBackgroundMode.unregisterOnClose(callback);

      await MinimalBackgroundMode.enter();
      expect(called, isFalse);
    });
  });
}
