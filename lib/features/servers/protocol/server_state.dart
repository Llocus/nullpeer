import 'dart:convert';

import 'certificate.dart';
import 'signatures.dart';

enum ChannelKind { text, voice, media }

const customRoleColors = [
  0xFFFF6B6B,
  0xFFFF9F43,
  0xFFF0B232,
  0xFF4FD17E,
  0xFF1ABC9C,
  0xFF00A3B8,
  0xFF5DADE2,
  0xFF7C8CFF,
  0xFFB58CFF,
  0xFFEB459E,
  0xFFE6E8EB,
  0xFF9AA0A6,
];

final _customRoleId = RegExp(r'^[a-z0-9]{1,12}$');

class CustomRole {
  const CustomRole({required this.id, required this.name, required this.color});

  final String id;
  final String name;
  final int color;

  static const maxName = 24;
  static const maxRoles = 30;

  CustomRole copyWith({String? name, int? color}) => CustomRole(id: id, name: name ?? this.name, color: color ?? this.color);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color};

  static CustomRole? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final color = json['color'];
    if (id is! String || !_customRoleId.hasMatch(id) || name is! String || name.trim().isEmpty || name.length > maxName) return null;
    if (color is! int || !customRoleColors.contains(color)) return null;
    return CustomRole(id: id, name: name, color: color);
  }
}

class ServerChannel {
  const ServerChannel({
    required this.id,
    required this.name,
    this.kind = ChannelKind.text,
    this.category = '',
    this.minRole = ServerRole.member,
    this.slowMode = 0,
    this.keyGeneration = 0,
    this.roles = const [],
  });

  final String id;
  final String name;
  final ChannelKind kind;
  final String category;
  final ServerRole minRole;
  final int slowMode;
  final int keyGeneration;
  final List<String> roles;

  static const maxName = 40;
  static final _idPattern = RegExp(r'^[a-z0-9]{1,24}$');

  bool get restricted => minRole != ServerRole.member;

  bool allows(ServerRole role) => role.index >= minRole.index;

  bool admits(ServerRole role, String? customRole) => allows(role) || (restricted && customRole != null && roles.contains(customRole));

  ServerChannel copyWith({String? name, String? category, ServerRole? minRole, int? slowMode, int? keyGeneration, List<String>? roles}) => ServerChannel(
    id: id,
    name: name ?? this.name,
    kind: kind,
    category: category ?? this.category,
    minRole: minRole ?? this.minRole,
    slowMode: slowMode ?? this.slowMode,
    keyGeneration: keyGeneration ?? this.keyGeneration,
    roles: roles ?? this.roles,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    if (category.isNotEmpty) 'category': category,
    if (minRole != ServerRole.member) 'min_role': minRole.name,
    if (slowMode > 0) 'slow': slowMode,
    if (keyGeneration > 0) 'key_gen': keyGeneration,
    if (roles.isNotEmpty) 'roles': roles,
  };

  static ServerChannel? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final kind = ChannelKind.values.asNameMap()[json['kind']];
    final category = json['category'] ?? '';
    final minRole = json['min_role'] == null ? ServerRole.member : ServerRole.parse(json['min_role']);
    final slow = json['slow'] ?? 0;
    final generation = json['key_gen'] ?? 0;
    final roles = json['roles'] ?? const [];
    if (roles is! List || roles.length > CustomRole.maxRoles || roles.any((role) => role is! String || !_customRoleId.hasMatch(role))) return null;
    if (id is! String || !_idPattern.hasMatch(id) || name is! String || name.trim().isEmpty || name.length > maxName) return null;
    if (kind == null || category is! String || category.length > maxName || minRole == null || slow is! int || slow < 0 || slow > 21600) return null;
    if (generation is! int || generation < 0 || (minRole != ServerRole.member) != (generation > 0)) return null;
    return ServerChannel(
      id: id,
      name: name,
      kind: kind,
      category: category,
      minRole: minRole,
      slowMode: slow,
      keyGeneration: generation,
      roles: roles.cast<String>(),
    );
  }
}

class ServerState {
  const ServerState({
    required this.serverId,
    required this.version,
    required this.channels,
    this.bans = const [],
    this.roles = const [],
    this.revoked = const [],
    this.epoch = 0,
    this.requireNickname = false,
    this.ownerId = '',
    this.icon = '',
    this.banner = '',
    this.mutes = const {},
    this.customRoles = const [],
    this.memberRoles = const {},
    this.signer = '',
    this.signerChain,
    this.signature = '',
  });

  final String serverId;
  final int version;
  final List<ServerChannel> channels;
  final List<String> bans;
  final List<CertificateChain> roles;
  final List<String> revoked;
  final int epoch;
  final bool requireNickname;
  final String ownerId;
  final String icon;
  final String banner;
  final Map<String, int> mutes;
  final List<CustomRole> customRoles;
  final Map<String, String> memberRoles;
  final String signer;
  final CertificateChain? signerChain;
  final String signature;

  static const maxChannels = 200;
  static const maxBans = 5000;
  static const maxRoles = 500;

  factory ServerState.initial(String serverId, {required String ownerId, required String text, required String voice}) => ServerState(
    serverId: serverId,
    version: 1,
    ownerId: ownerId,
    channels: [
      ServerChannel(id: 'general', name: text),
      ServerChannel(id: 'lounge', name: voice, kind: ChannelKind.voice),
    ],
  );

  ServerChannel? channel(String id) => channels.where((channel) => channel.id == id).firstOrNull;

  CertificateChain? roleOf(String userId) => roles.where((chain) => chain.certificate.subject == userId).firstOrNull;

  ServerRole rankOf(String userId) => userId.isNotEmpty && userId == ownerId ? ServerRole.owner : roleOf(userId)?.certificate.role ?? ServerRole.member;

  CustomRole? customRoleOf(String userId) {
    final id = memberRoles[userId];
    return id == null ? null : customRoles.where((role) => role.id == id).firstOrNull;
  }

  ServerState withChannels(List<ServerChannel> channels) => ServerState(
    serverId: serverId,
    version: version,
    channels: channels,
    bans: bans,
    roles: roles,
    revoked: revoked,
    epoch: epoch,
    requireNickname: requireNickname,
    ownerId: ownerId,
    icon: icon,
    banner: banner,
    mutes: mutes,
    customRoles: customRoles,
    memberRoles: memberRoles,
  );

  bool mutedAt(String userId, DateTime now) => (mutes[userId] ?? 0) > now.millisecondsSinceEpoch ~/ 1000;

  Map<String, dynamic> _content() => {
    'server_id': serverId,
    'version': version,
    'channels': [for (final channel in channels) channel.toJson()],
    'bans': bans,
    'roles': [for (final role in roles) role.toJson()],
    'revoked': revoked,
    'epoch': epoch,
    'require_nickname': requireNickname,
    if (ownerId.isNotEmpty) 'owner_id': ownerId,
    if (icon.isNotEmpty) 'icon': icon,
    if (banner.isNotEmpty) 'banner': banner,
    if (mutes.isNotEmpty) 'mutes': mutes,
    if (customRoles.isNotEmpty) 'custom_roles': [for (final role in customRoles) role.toJson()],
    if (memberRoles.isNotEmpty) 'member_roles': memberRoles,
  };

  String get signedText => 'nullpeer-server-state-v1|${jsonEncode(_content())}';

  ServerState next({
    List<ServerChannel>? channels,
    List<String>? bans,
    List<CertificateChain>? roles,
    List<String>? revoked,
    int? epoch,
    bool? requireNickname,
    String? icon,
    String? banner,
    Map<String, int>? mutes,
    List<CustomRole>? customRoles,
    Map<String, String>? memberRoles,
  }) => ServerState(
    serverId: serverId,
    version: version + 1,
    channels: channels ?? this.channels,
    bans: bans ?? this.bans,
    roles: roles ?? this.roles,
    revoked: revoked ?? this.revoked,
    epoch: epoch ?? this.epoch,
    requireNickname: requireNickname ?? this.requireNickname,
    ownerId: ownerId,
    icon: icon ?? this.icon,
    banner: banner ?? this.banner,
    mutes: mutes ?? this.mutes,
    customRoles: customRoles ?? this.customRoles,
    memberRoles: memberRoles ?? this.memberRoles,
  );

  ServerState signedBy(String publicKey, String value, {CertificateChain? chain}) => ServerState(
    serverId: serverId,
    version: version,
    channels: channels,
    bans: bans,
    roles: roles,
    revoked: revoked,
    epoch: epoch,
    requireNickname: requireNickname,
    ownerId: ownerId,
    icon: icon,
    banner: banner,
    mutes: mutes,
    customRoles: customRoles,
    memberRoles: memberRoles,
    signer: publicKey,
    signerChain: chain,
    signature: value,
  );

  Map<String, dynamic> toJson() => {..._content(), 'signer': signer, if (signerChain != null) 'signer_chain': signerChain!.toJson(), 'signature': signature};

  static ServerState? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['server_id'];
    final version = json['version'];
    final rawChannels = json['channels'];
    final rawBans = json['bans'] ?? const [];
    final rawRoles = json['roles'] ?? const [];
    final rawRevoked = json['revoked'] ?? const [];
    final epoch = json['epoch'] ?? 0;
    final requireNickname = json['require_nickname'] ?? false;
    final signer = json['signer'] ?? '';
    final signature = json['signature'] ?? '';
    final ownerId = json['owner_id'] ?? '';
    final icon = json['icon'] as String? ?? '';
    final banner = json['banner'] as String? ?? '';
    final rawMutes = json['mutes'] ?? const {};
    final rawCustomRoles = json['custom_roles'] ?? const [];
    final rawMemberRoles = json['member_roles'] ?? const {};
    if (rawCustomRoles is! List || rawCustomRoles.length > CustomRole.maxRoles || rawMemberRoles is! Map || rawMemberRoles.length > maxBans) return null;
    final customRoles = [for (final item in rawCustomRoles) ?CustomRole.fromJson(item)];
    if (customRoles.length != rawCustomRoles.length || customRoles.map((role) => role.id).toSet().length != customRoles.length) return null;
    final catalog = {for (final role in customRoles) role.id};
    if (rawMemberRoles.entries.any((entry) => entry.key is! String || entry.value is! String || !catalog.contains(entry.value))) return null;
    if (ownerId is! String || rawMutes is! Map || rawMutes.length > maxBans || rawMutes.values.any((value) => value is! int)) return null;
    if (serverId is! String || version is! int || version < 1 || rawChannels is! List || rawChannels.length > maxChannels) return null;
    if (rawBans is! List || rawBans.length > maxBans || rawRoles is! List || rawRoles.length > maxRoles || rawRevoked is! List) return null;
    if (epoch is! int || requireNickname is! bool || signer is! String || signature is! String) return null;
    final channels = [for (final item in rawChannels) ?ServerChannel.fromJson(item)];
    final roles = [for (final item in rawRoles) ?CertificateChain.fromJson(item)];
    if (channels.length != rawChannels.length || roles.length != rawRoles.length) return null;
    if (channels.map((channel) => channel.id).toSet().length != channels.length) return null;
    if (rawBans.any((item) => item is! String) || rawRevoked.any((item) => item is! String)) return null;
    final rawChain = json['signer_chain'];
    final chain = rawChain == null ? null : CertificateChain.fromJson(rawChain);
    if (rawChain != null && chain == null) return null;
    return ServerState(
      serverId: serverId,
      version: version,
      channels: channels,
      bans: rawBans.cast<String>(),
      roles: roles,
      revoked: rawRevoked.cast<String>(),
      epoch: epoch,
      requireNickname: requireNickname,
      ownerId: ownerId,
      icon: icon,
      banner: banner,
      mutes: {for (final entry in rawMutes.entries) entry.key.toString(): entry.value as int},
      customRoles: customRoles,
      memberRoles: {for (final entry in rawMemberRoles.entries) entry.key as String: entry.value as String},
      signer: signer,
      signerChain: chain,
      signature: signature,
    );
  }

  Future<bool> validFor({required String ownerKey, required ServerState? current, required DateTime now, Verifier verify = verifySignature}) async {
    if (current != null && ownerId != current.ownerId && current.ownerId.isNotEmpty) return false;
    if (signer == ownerKey) return verify(ownerKey, signedText, signature);
    final chain = signerChain;
    final base = current;
    if (chain == null || base == null || chain.certificate.subjectPublicKey != signer) return false;
    if (!await chain.valid(serverId: serverId, ownerKey: ownerKey, minEpoch: base.epoch, now: now, revoked: {...base.revoked}, verify: verify)) return false;
    if (!await verify(signer, signedText, signature)) return false;
    final actor = chain.certificate.subject;
    final rank = chain.certificate.role.index;
    final permissions = chain.certificate.permissions;
    bool outranks(String user) => user != actor && user != ownerId && base.rankOf(user).index < rank;
    if (epoch != base.epoch || requireNickname != base.requireNickname) return false;
    if (jsonEncode([for (final channel in channels) channel.toJson()]) != jsonEncode([for (final channel in base.channels) channel.toJson()]) &&
        permissions & Permission.manageChannels == 0) {
      return false;
    }
    final banned = bans.toSet().difference(base.bans.toSet());
    final unbanned = base.bans.toSet().difference(bans.toSet());
    if ((banned.isNotEmpty || unbanned.isNotEmpty) && permissions & Permission.kick == 0) return false;
    if (banned.any((user) => !outranks(user))) return false;
    final mutesChanged = jsonEncode(mutes) != jsonEncode(base.mutes);
    if (mutesChanged && permissions & Permission.mute == 0) return false;
    for (final user in {...mutes.keys, ...base.mutes.keys}) {
      if (mutes[user] != base.mutes[user] && !outranks(user)) return false;
    }
    final catalogChanged = jsonEncode([for (final role in customRoles) role.toJson()]) != jsonEncode([for (final role in base.customRoles) role.toJson()]);
    if ((catalogChanged || jsonEncode(memberRoles) != jsonEncode(base.memberRoles)) && permissions & Permission.manageRoles == 0) return false;
    for (final user in {...memberRoles.keys, ...base.memberRoles.keys}) {
      final kept = memberRoles[user] == base.memberRoles[user] || (memberRoles[user] == null && !customRoles.any((role) => role.id == base.memberRoles[user]));
      if (!kept && !outranks(user)) return false;
    }
    final before = {for (final role in base.roles) jsonEncode(role.toJson())};
    final after = {for (final role in roles) jsonEncode(role.toJson())};
    final added = roles.where((role) => !before.contains(jsonEncode(role.toJson())));
    final removed = base.roles.where((role) => !after.contains(jsonEncode(role.toJson())));
    final revokedChanged = jsonEncode(revoked) != jsonEncode(base.revoked);
    if ((added.isNotEmpty || removed.isNotEmpty || revokedChanged) && permissions & Permission.manageRoles == 0) return false;
    if (!revoked.toSet().containsAll(base.revoked)) return false;
    for (final role in [...added, ...removed]) {
      if (role.certificate.role.index >= rank || role.certificate.subject == actor) return false;
    }
    return true;
  }
}
