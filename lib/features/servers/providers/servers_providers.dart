import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_client.dart';
import '../../chat/providers/chat_providers.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/invite_link.dart';
import '../services/server_node.dart';
import '../services/server_voice.dart';
import '../services/servers_api.dart';
import '../services/servers_hub.dart';
import '../../calls/providers/call_providers.dart';

class ServersHubController extends Notifier<ServersHub?> {
  @override
  ServersHub? build() {
    final chat = ref.watch(chatControllerProvider.notifier);
    final subscription = chat.serversHubs.listen((hub) => state = hub);
    ref.onDispose(subscription.cancel);
    return chat.serversHub;
  }
}

final serversHubProvider = NotifierProvider<ServersHubController, ServersHub?>(ServersHubController.new);

class ServersTick extends Notifier<int> {
  @override
  int build() {
    final hub = ref.watch(serversHubProvider);
    if (hub == null) return 0;
    final subscription = hub.changes.listen((_) => state++);
    ref.onDispose(subscription.cancel);
    return 0;
  }
}

final serversTickProvider = NotifierProvider<ServersTick, int>(ServersTick.new);

final serverNodeProvider = Provider.family<ServerNode?, String>((ref, serverId) {
  ref.watch(serversTickProvider);
  return ref.watch(serversHubProvider)?.node(serverId);
});

class ServersState {
  const ServersState({this.servers = const [], this.ready = false});

  final List<Server> servers;
  final bool ready;

  Server? byId(String? id) => id == null ? null : servers.where((server) => server.id == id).firstOrNull;
}

String serversError(Object error) => switch (error) {
  ApiException(errorCode: final code) => code,
  ServersException(code: final code) => code,
  _ => 'ERR_NETWORK',
};

class ServersController extends Notifier<ServersState> {
  @override
  ServersState build() {
    ref.watch(serversTickProvider);
    final hub = ref.watch(serversHubProvider);
    return ServersState(servers: hub?.servers ?? const [], ready: hub != null);
  }

  ServersHub get _hub {
    final hub = ref.read(serversHubProvider);
    if (hub == null) throw const ServersException('ERR_NOT_CONNECTED');
    return hub;
  }

  Future<(String?, String?)> _run(Future<String?> Function(ServersHub hub) action) async {
    try {
      return (await action(_hub), null);
    } on Exception catch (error) {
      return (null, serversError(error));
    }
  }

  Future<void> load() async => ref.read(serversHubProvider)?.refresh();

  Future<(String?, String?)> create(String name, String description, {bool public = false}) =>
      _run((hub) => hub.create(name: name, description: description, public: public));

  Future<(ServerPreview?, String?)> preview(InviteLink invite) async {
    try {
      return (await _hub.preview(invite), null);
    } on Exception catch (error) {
      return (null, serversError(error));
    }
  }

  Future<(String?, String?)> join(InviteLink invite) => _run((hub) => hub.join(invite));

  Future<(String?, String?)> invite(String serverId, {int maxUses = 0, Duration? validFor}) =>
      _run((hub) => hub.invite(serverId, maxUses: maxUses, validFor: validFor));

  Future<String?> update(String serverId, {required String name, required String description}) async => (await _run((hub) async {
    await hub.update(serverId, name: name, description: description);
    return null;
  })).$2;

  Future<String?> leave(String serverId) async => (await _run((hub) async {
    await hub.leave(serverId);
    return null;
  })).$2;

  Future<String?> delete(String serverId) async => (await _run((hub) async {
    await hub.delete(serverId);
    return null;
  })).$2;
}

final serversControllerProvider = NotifierProvider<ServersController, ServersState>(ServersController.new);

class ServerVoiceController extends Notifier<VoiceSession?> {
  @override
  VoiceSession? build() {
    final hub = ref.watch(serversHubProvider);
    if (hub == null) return null;
    final alert = ref.read(systemCallAlertProvider);
    final subscription = hub.voice.changes.listen((session) {
      final previous = state;
      state = session;
      if (session != null && previous == null) {
        unawaited(alert.ongoing(hub.server(session.serverId)?.name ?? 'NullPeer'));
      } else if (session == null && previous != null) {
        unawaited(alert.ended());
      }
    });
    ref.onDispose(subscription.cancel);
    return hub.voice.session;
  }
}

final serverVoiceProvider = NotifierProvider<ServerVoiceController, VoiceSession?>(ServerVoiceController.new);

final serverUnreadProvider = Provider<Map<String, int>>((ref) {
  ref.watch(serversTickProvider);
  final hub = ref.watch(serversHubProvider);
  if (hub == null) return const {};
  return {
    for (final server in hub.servers)
      if ((hub.node(server.id)?.unreadTotal ?? 0) > 0) server.id: hub.node(server.id)!.unreadTotal,
  };
});

final memberAliasesProvider = Provider<Map<String, String>>((ref) => ref.watch(chatControllerProvider.select((state) => state.nicknames)));

typedef MemberLook = ({String name, bool aliased, Uint8List? photo});

MemberLook memberLook(ServerNode node, String userId, Map<String, String> aliases) {
  final member = node.memberOf(userId);
  final alias = aliases[userId];
  final fallback = member?.displayName ?? '#${userId.substring(0, userId.length < 6 ? userId.length : 6)}';
  return (name: alias != null && alias.isNotEmpty ? alias : fallback, aliased: alias != null && alias.isNotEmpty, photo: member?.photoBytes);
}

final memberHandleProvider = FutureProvider.autoDispose.family<MemberHandle?, (String, String)>((ref, key) async {
  final hub = ref.watch(serversHubProvider);
  final node = hub?.node(key.$1);
  if (hub == null || node == null) return null;
  final chain = node.roleOf(node.myId) == ServerRole.admin ? node.myChain : null;
  return hub.api.memberHandle(key.$1, key.$2, chain: chain);
});
