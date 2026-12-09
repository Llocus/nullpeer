import 'dart:io';

enum CastProtocol { upnpDlna, dialChromecast }

enum CastState { idle, connecting, playing, paused, stopped, error }

class CastDevice {
  final String id;
  final String name;
  final InternetAddress address;
  final Uri controlUrl;
  final CastProtocol protocol;
  final String? manufacturer;
  final String? modelName;

  const CastDevice({
    required this.id,
    required this.name,
    required this.address,
    required this.controlUrl,
    this.protocol = CastProtocol.upnpDlna,
    this.manufacturer,
    this.modelName,
  });

  @override
  bool operator ==(Object other) => identical(this, other) || other is CastDevice && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
