import 'dart:async';
import 'dart:convert';

import '../../../core/crypto/kdf.dart';
import '../../../core/realtime/peer_link.dart';
import '../../calls/services/call_media.dart';
import '../../calls/services/peer_volumes.dart';
import '../../../core/storage/sealed_documents.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/invite_link.dart';
import '../protocol/member_proof.dart';
import '../protocol/server_state.dart';
import '../protocol/signatures.dart';
import 'server_node.dart';
import 'server_voice.dart';
import 'servers_api.dart';

class ServersException implements Exception {
  const ServersException(this.code);

  final String code;
}

class ServersHub {
  ServersHub({
    required this.userId,
    required this.publicKey,
    required this.api,
    required this.link,
    required this.documents,
    required this.signer,
    required CallMedia media,
    required Future<IceConfig> Function() ice,
    bool Function()? busy,
    void Function(String sound)? onSound,
    PeerVolumes? volumes,
    this.defaultTextChannel = 'general',
    this.defaultVoiceChannel = 'Lounge',
  }) {
    voice = ServerVoice(media: media, ice: ice, nodeOf: node, busy: busy, onSound: onSound, volumes: volumes);
  }

  late final ServerVoice voice;

  final String userId;
  final String publicKey;
  final ServersApi api;
  final ServerLink link;
  final SealedDocuments documents;
  final Signer signer;
  final String defaultTextChannel;
  final String defaultVoiceChannel;

  static const _indexName = 'servers-index';
  static const syncFrame = 'srv_sync';

  final Map<String, ServerConfig> _configs = {};
  final Map<String, ServerNode> _nodes = {};
  final Map<String, StreamSubscription<void>> _nodeChanges = {};
  final Map<String, StreamSubscription<ServerPost>> _incomingSubs = {};
  final _incomingPosts = StreamController<(ServerNode, ServerPost)>.broadcast();
  List<Server> _servers = const [];
  final _changes = StreamController<void>.broadcast();
  bool _stopped = false;

  Stream<void> get changes => _changes.stream;

  Stream<(ServerNode, ServerPost)> get incomingPosts => _incomingPosts.stream;

  List<Server> get servers => [
    for (final s in _servers)
      _nodes[s.id]?.state != null
          ? s.copyWith(
              icon: _nodes[s.id]!.state!.icon.isNotEmpty ? _nodes[s.id]!.state!.icon : s.icon,
              banner: _nodes[s.id]!.state!.banner.isNotEmpty ? _nodes[s.id]!.state!.banner : s.banner,
            )
          : s,
  ];

  ServerNode? node(String serverId) => _nodes[serverId];

  bool _background = false;

  bool get background => _background;

  set background(bool value) {
    if (_background == value) return;
    _background = value;
    for (final node in _nodes.values) {
      node.paused = value;
    }
  }

  bool hasKey(String serverId) => _configs.containsKey(serverId);

  Server? server(String serverId) {
    final s = _servers.where((server) => server.id == serverId).firstOrNull;
    if (s == null) return null;
    final n = _nodes[serverId];
    if (n?.state != null) {
      return s.copyWith(icon: n!.state!.icon.isNotEmpty ? n.state!.icon : s.icon, banner: n.state!.banner.isNotEmpty ? n.state!.banner : s.banner);
    }
    return s;
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void>? _starting;

  Future<void> get ready => _starting ?? Future<void>.value();

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    final index = await documents.load(_indexName);
    final configs = index?['servers'];
    if (configs is Map) {
      for (final entry in configs.entries) {
        final config = ServerConfig.fromJson(entry.value);
        if (config != null && config.serverId == entry.key && config.proof.userId == userId) _configs[config.serverId] = config;
      }
    }
    for (final config in _configs.values) {
      await _open(config);
    }
    _changed();
    await refresh();
  }

  Future<void> refresh() async {
    try {
      _servers = await api.mine();
    } on Exception {
      return;
    }
    final listed = _servers.map((server) => server.id).toSet();
    for (final id in _configs.keys.where((id) => !listed.contains(id)).toList()) {
      await _drop(id);
    }
    _changed();
  }

  Future<ServerNode> _open(ServerConfig config, {ServerState? initialState, List<String> peers = const []}) async {
    final existing = _nodes[config.serverId];
    if (existing != null) return existing;
    final node = ServerNode(
      config: config,
      link: link,
      documents: documents,
      signer: signer,
      peerSource: (count) => api.peers(config.serverId, count: count),
      initialState: initialState,
    )..paused = _background;
    _nodes[config.serverId] = node;
    _nodeChanges[config.serverId] = node.changes.listen((_) => _changed());
    _incomingSubs[config.serverId] = node.incomingPosts.listen((post) {
      if (!_incomingPosts.isClosed) _incomingPosts.add((node, post));
    });
    await node.start();
    if (peers.isNotEmpty) node.addCandidates(peers);
    return node;
  }

  Future<void> _saveIndex() async {
    await documents.save(_indexName, {
      'servers': {for (final entry in _configs.entries) entry.key: entry.value.toJson()},
    });
    _shareWithOwnDevices();
  }

  Future<void> _drop(String serverId) async {
    if (voice.session?.serverId == serverId) await voice.leave();
    _configs.remove(serverId);
    await _nodeChanges.remove(serverId)?.cancel();
    await _incomingSubs.remove(serverId)?.cancel();
    await _nodes.remove(serverId)?.forget();
    await _saveIndex();
  }

  void _shareWithOwnDevices() {
    if (_configs.isEmpty) return;
    unawaited(
      link.send(userId, syncFrame, {
        'servers': {for (final entry in _configs.entries) entry.key: entry.value.toJson()},
      }),
    );
  }

  Future<void> _receiveSync(Map<String, dynamic> body) async {
    final servers = body['servers'];
    if (servers is! Map) return;
    final fresh = <ServerConfig>[];
    for (final entry in servers.entries.take(100)) {
      final config = ServerConfig.fromJson(entry.value);
      if (config == null || config.serverId != entry.key || _configs.containsKey(config.serverId)) continue;
      if (config.proof.userId != userId || config.proof.publicKey != publicKey) continue;
      fresh.add(config);
    }
    if (fresh.isEmpty) return;
    await refresh();
    final listed = _servers.map((server) => server.id).toSet();
    var added = false;
    for (final config in fresh) {
      if (!listed.contains(config.serverId)) continue;
      _configs[config.serverId] = config;
      await _open(config);
      added = true;
    }
    if (!added) return;
    await _saveIndex();
    _changed();
  }

  Future<void> onFrame(String sender, String type, Map<String, dynamic> body) async {
    if (type == syncFrame) {
      if (sender == userId) await _receiveSync(body);
      return;
    }
    final serverId = body['s'];
    if (serverId is! String) return;
    await _nodes[serverId]?.onFrame(sender, type, body);
  }

  void peerReady(String user) {
    if (user == userId) _shareWithOwnDevices();
    for (final node in _nodes.values) {
      node.peerReady(user);
    }
  }

  Future<String> create({required String name, required String description, required bool public}) async {
    final serverId = await api.create(name: name.trim(), description: description.trim(), ownerPublicKey: publicKey, public: public);
    final receipt = await api.receipt(serverId);
    if (receipt == null || receipt.userPublicKey != publicKey) throw const ServersException('ERR_SERVER_RECEIPT');
    final config = ServerConfig(
      serverId: serverId,
      key: base64Encode(Kdf.randomBytes(32)),
      ownerKey: publicKey,
      public: public,
      receiptKey: await api.receiptKey(),
      proof: MemberProof(receipt),
    );
    final draft = ServerState.initial(serverId, ownerId: userId, text: defaultTextChannel, voice: defaultVoiceChannel);
    final initial = draft.signedBy(publicKey, await signer(draft.signedText));
    _configs[serverId] = config;
    await _saveIndex();
    final node = await _open(config, initialState: initial);
    await node.persistNow();
    await refresh();
    return serverId;
  }

  Future<ServerPreview> preview(InviteLink invite) => api.preview(hashToken(invite.token));

  Future<String> join(InviteLink invite) async {
    final known = _configs[invite.serverId];
    if (known != null) return invite.serverId;
    final result = await api.join(tokenHash: hashToken(invite.token));
    final receipt = result.receipt;
    if (result.serverId != invite.serverId || receipt == null || receipt.userId != userId || receipt.userPublicKey != publicKey) {
      throw const ServersException('ERR_SERVER_RECEIPT');
    }
    final config = ServerConfig(
      serverId: invite.serverId,
      key: invite.key,
      ownerKey: invite.ownerKey,
      public: invite.public,
      receiptKey: await api.receiptKey(),
      proof: MemberProof(receipt, invite: invite.authorization),
    );
    final valid = await config.proof.valid(
      serverId: config.serverId,
      public: config.public,
      ownerKey: config.ownerKey,
      receiptKey: config.receiptKey,
      minEpoch: 0,
      now: DateTime.now(),
      revoked: const {},
    );
    if (!valid) throw const ServersException('ERR_INVITE_INVALID');
    _configs[config.serverId] = config;
    await _saveIndex();
    await _open(config, peers: result.peers);
    await refresh();
    return config.serverId;
  }

  Future<String> invite(String serverId, {int maxUses = 0, Duration? validFor}) async {
    final config = _configs[serverId];
    final node = _nodes[serverId];
    if (config == null || node == null) throw const ServersException('ERR_SERVER_NO_KEY');
    if (!node.can(Permission.createInvite)) throw const ServersException('ERR_FORBIDDEN');
    final chain = node.myChain;
    final token = base64Url.encode(Kdf.randomBytes(24)).replaceAll('=', '');
    final hash = hashToken(token);
    final expires = validFor == null ? 0 : DateTime.now().add(validFor).millisecondsSinceEpoch ~/ 1000;
    await api.createInvite(serverId, hash, maxUses: maxUses, expiresAt: expires, chain: chain);
    final authorization = config.public
        ? null
        : InviteAuthorization(
            serverId: serverId,
            tokenHash: hash,
            expires: expires,
            signature: await signer(InviteAuthorization.textFor(serverId, hash, expires)),
            issuer: chain,
          );
    return InviteLink(
      serverId: serverId,
      token: token,
      key: config.key,
      ownerKey: config.ownerKey,
      public: config.public,
      authorization: authorization,
    ).toLink();
  }

  ServerNode _node(String serverId) {
    final node = _nodes[serverId];
    if (node == null) throw const ServersException('ERR_SERVER_NO_KEY');
    return node;
  }

  Future<List<ServerInviteInfo>> invites(String serverId) => api.invites(serverId, chain: _node(serverId).myChain);

  Future<void> revokeInvite(String serverId, String tokenHash) => api.revokeInvite(serverId, tokenHash, chain: _node(serverId).myChain);

  Future<void> revokeAllInvites(String serverId) => api.revokeAllInvites(serverId, chain: _node(serverId).myChain);

  Future<void> setRole(String serverId, String userId, ServerRole role, {int? permissions}) async {
    final node = _node(serverId);
    final chain = node.myChain;
    final (ok, previous) = await node.setRole(userId, role, permissions: permissions);
    if (!ok) throw const ServersException('ERR_FORBIDDEN');
    if (previous != null) await api.revokeCertificate(serverId, previous, chain: chain);
  }

  Future<void> ban(String serverId, String userId) async {
    final node = _node(serverId);
    final chain = node.myChain;
    if (!await node.ban(userId)) throw const ServersException('ERR_FORBIDDEN');
    await api.kick(serverId, userId, chain: chain);
  }

  Future<void> unban(String serverId, String userId) async {
    final node = _node(serverId);
    if (!await node.unban(userId)) throw const ServersException('ERR_FORBIDDEN');
    await api.unban(serverId, userId, chain: node.myChain);
  }

  Future<void> update(String serverId, {required String name, required String description}) async {
    await api.update(serverId, name: name.trim(), description: description.trim());
    await refresh();
  }

  Future<void> leave(String serverId) async {
    await api.leave(serverId);
    await _drop(serverId);
    await refresh();
  }

  Future<void> delete(String serverId) async {
    await api.delete(serverId);
    await _drop(serverId);
    await refresh();
  }

  bool activityMember(String conversation, String user) {
    final parts = conversation.split(':');
    if (parts.length != 3 || parts.first != 'srv') return false;
    return _nodes[parts[1]]?.canPlay(parts[2], user) ?? false;
  }

  Set<String> get blobIds => {for (final node in _nodes.values) ...node.blobIds};

  Set<String> ownBlobsSince(DateTime since) => {for (final node in _nodes.values) ...node.ownBlobsSince(since)};

  int pruneAll({int keepPerChannel = 300, int? olderThanMs}) {
    var pruned = 0;
    for (final node in _nodes.values) {
      pruned += node.prune(keepPerChannel: keepPerChannel, olderThanMs: olderThanMs);
    }
    return pruned;
  }

  Future<void> dispose() async {
    if (_stopped) return;
    _stopped = true;
    await voice.dispose();
    for (final subscription in _nodeChanges.values) {
      await subscription.cancel();
    }
    for (final subscription in _incomingSubs.values) {
      await subscription.cancel();
    }
    for (final node in _nodes.values) {
      await node.stop();
    }
    _nodes.clear();
    await _changes.close();
    await _incomingPosts.close();
  }
}
