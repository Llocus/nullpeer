import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BackgroundConnection {
  const BackgroundConnection({this._channel = const MethodChannel('nullpeer/background')});

  final MethodChannel _channel;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> _call(String method, {bool fallback = false}) async {
    if (!supported) return fallback;
    try {
      return await _channel.invokeMethod<bool>(method) ?? fallback;
    } on PlatformException {
      return fallback;
    } on MissingPluginException {
      return fallback;
    }
  }

  Future<bool> start() => _call('start');

  Future<bool> stop() => _call('stop');

  Future<bool> running() => _call('running');

  Future<bool> batteryExempt() => _call('batteryExempt', fallback: true);

  Future<bool> requestBatteryExemption() => _call('requestBatteryExemption');

  Future<bool> fullScreenAllowed() => _call('fullScreenAllowed', fallback: true);

  Future<bool> requestFullScreen() => _call('requestFullScreen');

  Future<bool> openNotificationChannel() => _call('openNotificationChannel');
}
