import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/media/services/download_queue_service.dart';

class MinimalBackgroundMode {
  MinimalBackgroundMode._();

  static const MethodChannel _channel = MethodChannel('nullpeer/background');
  static bool _active = false;
  static final List<FutureOr<void> Function()> _onClose = [];
  static final List<VoidCallback> _onResume = [];

  static bool get active => _active;

  static void initialize() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'ping':
          return true;
        case 'appClosed':
          await enter();
          return true;
      }
      return null;
    });
  }

  static void registerOnClose(FutureOr<void> Function() callback) {
    _onClose.add(callback);
  }

  static void unregisterOnClose(FutureOr<void> Function() callback) {
    _onClose.remove(callback);
  }

  static void registerOnResume(VoidCallback callback) {
    _onResume.add(callback);
  }

  static void unregisterOnResume(VoidCallback callback) {
    _onResume.remove(callback);
  }

  static Future<void> enter() async {
    if (_active) return;
    _active = true;
    for (final callback in List.of(_onClose)) {
      try {
        await callback();
      } catch (_) {}
    }
    DownloadQueue.instance.pauseAll();
  }

  static void exit() {
    if (!_active) return;
    _active = false;
    for (final callback in List.of(_onResume)) {
      try {
        callback();
      } catch (_) {}
    }
    DownloadQueue.instance.resumeAll();
  }

  @visibleForTesting
  static void resetForTesting() {
    _active = false;
    _onClose.clear();
    _onResume.clear();
  }
}
