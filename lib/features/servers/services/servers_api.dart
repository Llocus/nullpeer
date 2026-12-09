import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/api_client.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/member_proof.dart';

String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

class JoinResult {
  const JoinResult({required this.serverId, required this.name, required this.description, required this.peers, required this.receipt});

  final String serverId;
  final String name;
  final String description;
  final List<String> peers;
  final JoinReceipt? receipt;
}

class ServerInviteInfo {
  const ServerInviteInfo({
    required this.hash,
    required this.maxUses,
    required this.uses,
    required this.expiresAt,
    required this.revoked,
    required this.createdAt,
  });

  final String hash;
  final int maxUses;
  final int uses;
  final int expiresAt;
  final bool revoked;
  final int createdAt;
}

class MemberHandle {
  const MemberHandle(this.handle, {required this.shared});

  final String handle;
  final bool shared;
}

class ServersApi {
  ServersApi(this._api);

  final ApiClient _api;

  Future<List<Server>> mine() async {
    final body = await _api.getJson('/api/servers');
    final list = body['servers'];
    return list is List
        ? [
            for (final item in list)
              if (item is Map<String, dynamic>) Server.fromJson(item),
          ]
        : const [];
  }

  Future<String> create({required String name, required String description, required String ownerPublicKey, required bool public}) async {
    final body = await _api.postJson('/api/servers', body: {'name': name, 'description': description, 'owner_public_key': ownerPublicKey, 'public': public});
    return body['server_id'] as String;
  }

  Future<void> update(String serverId, {required String name, required String description}) =>
      _api.post('/api/servers/update', body: {'server_id': serverId, 'name': name, 'description': description});

  Future<void> delete(String serverId) => _api.post('/api/servers/delete', body: {'server_id': serverId});

  Future<void> createInvite(String serverId, String tokenHash, {int maxUses = 0, int expiresAt = 0, CertificateChain? chain}) => _api.post(
    '/api/servers/invites',
    body: {'server_id': serverId, 'token_hash': tokenHash, 'max_uses': maxUses, 'expires_at': expiresAt, if (chain != null) 'chain': chain.toJson()},
  );

  Future<List<ServerInviteInfo>> invites(String serverId, {CertificateChain? chain}) async {
    final body = await _api.postJson('/api/servers/invites/list', body: {'server_id': serverId, if (chain != null) 'chain': chain.toJson()});
    final list = body['invites'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map)
          ServerInviteInfo(
            hash: item['hash'] as String? ?? '',
            maxUses: item['max_uses'] as int? ?? 0,
            uses: item['uses'] as int? ?? 0,
            expiresAt: item['expires_at'] as int? ?? 0,
            revoked: item['revoked'] == true,
            createdAt: item['created_at'] as int? ?? 0,
          ),
    ];
  }

  Future<void> revokeInvite(String serverId, String tokenHash, {CertificateChain? chain}) =>
      _api.post('/api/servers/invites/revoke', body: {'server_id': serverId, 'token_hash': tokenHash, if (chain != null) 'chain': chain.toJson()});

  Future<void> revokeAllInvites(String serverId, {CertificateChain? chain}) =>
      _api.post('/api/servers/invites/revoke-all', body: {'server_id': serverId, if (chain != null) 'chain': chain.toJson()});

  Future<ServerPreview> preview(String tokenHash) async =>
      ServerPreview.fromJson(await _api.getJson('/api/servers/invites/preview', query: {'token_hash': tokenHash}));

  Future<JoinResult> join({String tokenHash = '', String serverId = ''}) async {
    final body = await _api.postJson(
      '/api/servers/join',
      body: {if (tokenHash.isNotEmpty) 'token_hash': tokenHash, if (serverId.isNotEmpty) 'server_id': serverId},
    );
    final peers = body['peers'];
    return JoinResult(
      serverId: body['server_id'] as String,
      name: body['name'] as String? ?? '',
      description: body['description'] as String? ?? '',
      peers: peers is List ? peers.whereType<String>().toList() : const [],
      receipt: JoinReceipt.fromJson(body['receipt']),
    );
  }

  Future<void> leave(String serverId) => _api.post('/api/servers/leave', body: {'server_id': serverId});

  Future<List<String>> peers(String serverId, {int count = 4}) async {
    final body = await _api.postJson('/api/servers/peers', body: {'server_id': serverId, 'count': count});
    final list = body['peers'];
    return list is List ? list.whereType<String>().toList() : const [];
  }

  Future<JoinReceipt?> receipt(String serverId) async => JoinReceipt.fromJson(await _api.getJson('/api/servers/receipt', query: {'server_id': serverId}));

  Future<String> receiptKey() async => (await _api.getJson('/api/servers/receipt-key'))['public_key'] as String;

  Future<void> kick(String serverId, String userId, {CertificateChain? chain}) =>
      _api.post('/api/servers/kick', body: {'server_id': serverId, 'user_id': userId, if (chain != null) 'chain': chain.toJson()});

  Future<void> unban(String serverId, String userId, {CertificateChain? chain}) =>
      _api.post('/api/servers/unban', body: {'server_id': serverId, 'user_id': userId, if (chain != null) 'chain': chain.toJson()});

  Future<void> revokeCertificate(String serverId, CertificateChain target, {CertificateChain? chain}) =>
      _api.post('/api/servers/certificates/revoke', body: {'server_id': serverId, 'target': target.toJson(), if (chain != null) 'chain': chain.toJson()});

  Future<void> bumpEpoch(String serverId, int epoch, String signature) =>
      _api.post('/api/servers/epoch', body: {'server_id': serverId, 'epoch': epoch, 'signature': signature});

  Future<void> shareHandle(String serverId, bool show) => _api.post('/api/servers/profile', body: {'server_id': serverId, 'show_handle': show});

  Future<MemberHandle?> memberHandle(String serverId, String userId, {CertificateChain? chain}) async {
    try {
      final body = await _api.postJson(
        '/api/servers/member-handle',
        body: {'server_id': serverId, 'user_id': userId, if (chain != null) 'chain': chain.toJson()},
      );
      final handle = body['handle'];
      return handle is String && handle.isNotEmpty ? MemberHandle(handle, shared: body['shared'] == true) : null;
    } on ApiException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }
}
