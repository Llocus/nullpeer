import 'dart:async';
import 'dart:io';

Future<String> networkFingerprint() async {
  try {
    final interfaces = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false, type: InternetAddressType.any);
    final addresses = [
      for (final interface in interfaces)
        for (final address in interface.addresses) '${interface.name}=${address.address}',
    ]..sort();
    return addresses.join(',');
  } on Object {
    return '';
  }
}

Stream<void> networkChanges({Duration every = const Duration(seconds: 3), Future<String> Function() fingerprint = networkFingerprint}) {
  late final StreamController<void> controller;
  Timer? timer;
  var stopped = false;
  String? last;

  Future<void> check() async {
    final current = await fingerprint();
    if (stopped) return;
    final changed = last != null && current != last;
    last = current;
    if (changed) controller.add(null);
    if (!stopped) timer = Timer(every, () => unawaited(check()));
  }

  controller = StreamController<void>(
    onListen: () => unawaited(check()),
    onCancel: () {
      stopped = true;
      timer?.cancel();
    },
  );
  return controller.stream;
}
