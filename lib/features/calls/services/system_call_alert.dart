import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class CallAlertAction {
  const CallAlertAction(this.action, this.key);

  final String action;
  final String key;

  bool get accept => action == 'accept';
}

class SystemCallAlert {
  SystemCallAlert({this._channel = const MethodChannel('nullpeer/calls')}) {
    if (supported) {
      _channel.setMethodCallHandler((call) async {
        final arguments = call.arguments;
        if (call.method != 'action' || arguments is! Map) return;
        final action = arguments['action'];
        final key = arguments['key'];
        if ((action == 'accept' || action == 'decline') && key is String && key.isNotEmpty && !_actions.isClosed) {
          _actions.add(CallAlertAction(action as String, key));
        }
      });
    }
  }

  final MethodChannel _channel;
  final _actions = StreamController<CallAlertAction>.broadcast();

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<CallAlertAction> get actions => _actions.stream;

  Future<bool> show({required String key, required String name, required String subtitle, required bool video, Uint8List? photo}) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('show', {'key': key, 'name': name, 'subtitle': subtitle, 'video': video, 'photo': photo}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> ongoing(String name) => _invoke('ongoing', {'name': name});

  Future<void> ended() => _invoke('ended');

  Future<void> cancel() => _invoke('cancel');

  Future<Map<String, bool?>> permissionStatus() async {
    if (!supported) return const {};
    try {
      final status = await _channel.invokeMapMethod<String, Object?>('permissionStatus') ?? const {};
      return {for (final entry in status.entries) entry.key: entry.value is bool ? entry.value as bool : null};
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  Future<void> openPermission(String which) => _invoke('openPermission', {'which': which});

  Future<void> _invoke(String method, [Map<String, Object?>? arguments]) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
