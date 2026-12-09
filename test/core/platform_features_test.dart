import 'dart:io';

import 'package:nullpeer/core/files/rate_limiter.dart';
import 'package:nullpeer/core/platform/desktop_window.dart';
import 'package:nullpeer/core/platform/file_descriptor_limit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('File descriptor limit', () {
    test('raiseFileDescriptorLimit does not crash and reports limit', () {
      final initial = currentFileDescriptorLimit();
      final raised = raiseFileDescriptorLimit();
      if (Platform.isLinux) {
        expect(raised, greaterThanOrEqualTo(initial));
      } else {
        expect(raised, -1);
      }
    });
  });

  group('RateLimiter', () {
    test('enforces rate ceiling over multi-chunk transmission', () async {
      var now = DateTime(2026, 11, 17, 12);
      var totalWait = Duration.zero;
      final limiter = RateLimiter(
        1024 * 1024, // 1 MiB/s
        clock: () => now,
        waiter: (d) async {
          totalWait += d;
          now = now.add(d);
        },
      );

      for (var i = 0; i < 256; i++) {
        await limiter.consume(16 * 1024); // 256 * 16 KiB = 4 MiB
      }
      expect(totalWait.inMilliseconds, inInclusiveRange(3900, 4000));
    });

    test('idle period does not accumulate burst credit', () async {
      var now = DateTime(2026, 11, 17, 12);
      var waits = 0;
      final limiter = RateLimiter(
        1024 * 1024,
        clock: () => now,
        waiter: (d) async {
          waits++;
          now = now.add(d);
        },
      );

      await limiter.consume(512 * 1024);
      now = now.add(const Duration(seconds: 60)); // idle for 1 minute
      await limiter.consume(512 * 1024);
      await limiter.consume(512 * 1024);
      expect(waits, 1);
    });
  });

  group('DesktopWindow channel', () {
    test('DesktopWindow responds to visibilityChanged event', () async {
      DesktopWindow.init();
      expect(DesktopWindow.visible.value, isTrue);

      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final codec = const StandardMethodCodec();

      await messenger.handlePlatformMessage('nullpeer/window', codec.encodeMethodCall(const MethodCall('visibilityChanged', false)), (_) {});
      expect(DesktopWindow.visible.value, isFalse);

      await messenger.handlePlatformMessage('nullpeer/window', codec.encodeMethodCall(const MethodCall('visibilityChanged', true)), (_) {});
      expect(DesktopWindow.visible.value, isTrue);
    });
  });
}
