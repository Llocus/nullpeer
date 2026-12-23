import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DesktopWindow {
  static const MethodChannel _channel = MethodChannel('nullpeer/window');
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> focused = ValueNotifier<bool>(true);
  static String? _badge;
  static Future<void> _badging = Future.value();

  static bool get isSupported => !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  static void init() {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'visibilityChanged') {
        visible.value = call.arguments == true;
      } else if (call.method == 'focusChanged') {
        focused.value = call.arguments == true;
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

  static Future<bool> copyImage(Uint8List png) async {
    if (!isSupported || !Platform.isLinux) return false;
    try {
      return await _channel.invokeMethod<bool>('copyImage', png) ?? false;
    } catch (_) {
      return false;
    }
  }

  static String badgeLabel(int count) => count <= 0 ? '' : (count > 9 ? '9+' : '$count');

  static void setBadge(int count) {
    if (!isSupported || !Platform.isLinux) return;
    final label = badgeLabel(count);
    if (label == _badge) return;
    _badge = label;
    _badging = _badging.then((_) => _channel.invokeMethod<void>('setBadge', {'count': count})).catchError((Object _) {});
  }
}
