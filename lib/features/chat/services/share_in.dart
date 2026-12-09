import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'share_received.dart';

class ShareIn {
  ShareIn._();
  static final ShareIn instance = ShareIn._();

  static const _channel = MethodChannel('nullpeer/share');
  bool _started = false;

  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> start() async {
    if (_started || !available) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'received') deliver(call.arguments);
      return null;
    });
    try {
      final pending = await _channel.invokeListMethod<Object?>('pending') ?? const [];
      pending.forEach(deliver);
    } on PlatformException {
      _started = false;
    } on MissingPluginException {
      _started = false;
    }
  }

  @visibleForTesting
  static void deliver(Object? share) {
    if (share is! Map) return;
    final text = share['text'];
    final files = share['files'];
    final items = filterShared(
      text: text is String ? text : null,
      files: [
        if (files is List)
          for (final file in files)
            if (file is Map && file['path'] is String) (path: file['path'] as String, name: file['name'] is String ? file['name'] as String : null),
      ],
    );
    if (items.isNotEmpty) PendingShare.instance.receive(items);
  }
}
