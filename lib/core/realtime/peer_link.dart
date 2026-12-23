import 'dart:async';
import 'dart:typed_data';

class IceConfig {
  const IceConfig({this.urls = const [], this.username, this.credential});

  final List<String> urls;
  final String? username;
  final String? credential;

  factory IceConfig.fromJson(Map<String, dynamic> json) => IceConfig(
    urls: (json['urls'] as List? ?? const []).whereType<String>().toList(),
    username: json['username'] as String?,
    credential: json['credential'] as String?,
  );
}

abstract interface class PeerChannel {
  Stream<Object> get frames;
  Future<void> get closed;
  Stream<void> get stalls;
  Stream<void> get recoveries;
  bool get stalled;
  bool get isOpen;
  int get bufferedAmount;
  Future<int> queued();
  Future<bool?> relayed();
  void sendText(String text);
  void sendBinary(Uint8List bytes);
  Future<void> close();
}

abstract interface class PeerSession {
  Future<String> createOffer({bool trickle = false});
  Future<String> acceptOffer(String sdp, {bool trickle = false});
  Future<void> acceptAnswer(String sdp);
  Future<String> restart();
  Stream<String> get candidates;
  Future<void> addCandidate(String candidate);
  Future<PeerChannel> get channel;
  Future<void> close();
}

abstract interface class PeerConnector {
  Future<PeerSession> open(IceConfig ice);
}
