import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

const _service = 'org.freedesktop.secrets';

Future<bool> systemKeyringReady() async {
  if (!Platform.isLinux) return true;
  final DBusClient client;
  try {
    client = DBusClient.session();
  } on Object {
    return false;
  }
  try {
    final names = await client.listNames().timeout(const Duration(seconds: 3));
    if (!names.contains(_service)) {
      final activatable = await client.listActivatableNames().timeout(const Duration(seconds: 3));
      if (!activatable.contains(_service)) return false;
    }
    final reply = await DBusRemoteObject(client, name: _service, path: DBusObjectPath('/org/freedesktop/secrets'))
        .callMethod('org.freedesktop.Secret.Service', 'ReadAlias', [const DBusString('default')], replySignature: DBusSignature('o'))
        .timeout(const Duration(seconds: 5));
    return (reply.returnValues.first as DBusObjectPath).value != '/';
  } on Object {
    return false;
  } finally {
    unawaited(client.close());
  }
}
