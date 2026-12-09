import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('nullpeer/network');

Future<bool> metered() async {
  if (!Platform.isAndroid) return false;
  try {
    return await _channel.invokeMethod<bool>('metered') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
