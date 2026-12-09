import '../../chat/services/chat_service.dart';
import '../../chat/services/peer_transport.dart';
import 'server_node.dart';

class ChatServerLink implements ServerLink {
  ChatServerLink(this._chat, this._transport);

  final ChatService _chat;
  final PeerTransport _transport;

  @override
  String get userId => _chat.userId;

  @override
  String get deviceId => _transport.deviceId;

  @override
  Stream<String> get ready => _transport.peerReady;

  @override
  bool linked(String user) => _transport.openDevices(user).isNotEmpty;

  @override
  void reach(Iterable<String> users) {
    for (final user in users) {
      _transport.reach(user);
    }
  }

  @override
  Future<bool> send(String user, String type, Map<String, dynamic> body) => _chat.sendLive(user, type, body);
}
