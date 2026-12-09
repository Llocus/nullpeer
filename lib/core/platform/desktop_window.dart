import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DesktopWindow {
  static const MethodChannel _channel = MethodChannel('nullpeer/window');
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(true);

  static bool get isSupported => !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  static void init() {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'visibilityChanged') {
        visible.value = call.arguments == true;
      }
    });
  }

  static Future<String?> geometry() async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<String>('geometry');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isMinimized() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isMinimized') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setFullscreen(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('setFullscreen', enabled);
    } catch (_) {}
  }

  static Future<void> show() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('show');
    } catch (_) {}
  }

  static Future<void> attention() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('attention');
    } catch (_) {}
  }
}
