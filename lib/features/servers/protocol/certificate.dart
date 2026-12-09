import 'signatures.dart';

class Permission {
  Permission._();

  static const createInvite = 1 << 0;
  static const revokeInvite = 1 << 1;
  static const kick = 1 << 2;
  static const mute = 1 << 3;
  static const manageChannels = 1 << 4;
  static const manageRoles = 1 << 5;
  static const deleteMessages = 1 << 6;
  static const moveVoice = 1 << 7;
  static const all = (1 << 8) - 1;

  static const moderator = createInvite | kick | mute | deleteMessages | moveVoice;
  static const admin = all;
}

enum ServerRole {
  member,
  moderator,
  admin,
  owner;

  static ServerRole? parse(Object? value) => switch (value) {
    'member' => member,
    'moderator' => moderator,
    'admin' => admin,
    _ => null,
  };
}

class Certificate {
  const Certificate({
    required this.serverId,
    required this.subject,
    required this.subjectPublicKey,
    required this.role,
    required this.permissions,
    required this.epoch,
    required this.serial,
    required this.expires,
    this.signature = '',
  });

  final String serverId;
  final String subject;
  final String subjectPublicKey;
  final ServerRole role;
  final int permissions;
  final int epoch;
  final String serial;
  final int expires;
  final String signature;

  String get signedText => 'nullpeer-certificate-v1|$serverId|$subject|$subjectPublicKey|${role.name}|$permissions|$epoch|$serial|$expires';

  Certificate signedWith(String value) => Certificate(
    serverId: serverId,
    subject: subject,
    subjectPublicKey: subjectPublicKey,
    role: role,
    permissions: permissions,
    epoch: epoch,
    serial: serial,
    expires: expires,
    signature: value,
  );

  bool usable(String server, int minEpoch, DateTime now) =>
      serverId == server &&
      role != ServerRole.owner &&
      permissions >= 0 &&
      permissions & ~Permission.all == 0 &&
      (expires == 0 || now.millisecondsSinceEpoch ~/ 1000 <= expires) &&
      epoch >= minEpoch &&
      serial.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'server_id': serverId,
    'subject': subject,
    'subject_public_key': subjectPublicKey,
    'role': role.name,
    'permissions': permissions,
    'epoch': epoch,
    'serial': serial,
    'expires': expires,
    'signature': signature,
  };

  static Certificate? fromJson(Object? json) {
    if (json is! Map) return null;
    final role = ServerRole.parse(json['role']);
    final values = [json['server_id'], json['subject'], json['subject_public_key'], json['serial'], json['signature']];
    final permissions = json['permissions'];
    final epoch = json['epoch'];
    final expires = json['expires'];
    if (role == null || values.any((value) => value is! String) || permissions is! int || epoch is! int || expires is! int) return null;
    return Certificate(
      serverId: json['server_id'] as String,
      subject: json['subject'] as String,
      subjectPublicKey: json['subject_public_key'] as String,
      role: role,
      permissions: permissions,
      epoch: epoch,
      serial: json['serial'] as String,
      expires: expires,
      signature: json['signature'] as String,
    );
  }
}

class CertificateChain {
  const CertificateChain(this.certificate, {this.issuer});

  final Certificate certificate;
  final Certificate? issuer;

  Map<String, dynamic> toJson() => {'certificate': certificate.toJson(), if (issuer != null) 'issuer': issuer!.toJson()};

  static CertificateChain? fromJson(Object? json) {
    if (json is! Map) return null;
    final certificate = Certificate.fromJson(json['certificate']);
    if (certificate == null) return null;
    if (json['issuer'] == null) return CertificateChain(certificate);
    final issuer = Certificate.fromJson(json['issuer']);
    return issuer == null ? null : CertificateChain(certificate, issuer: issuer);
  }

  Future<bool> valid({
    required String serverId,
    required String ownerKey,
    required int minEpoch,
    required DateTime now,
    required Set<String> revoked,
    Verifier verify = verifySignature,
  }) async {
    final leaf = certificate;
    if (!leaf.usable(serverId, minEpoch, now) || revoked.contains(leaf.serial)) return false;
    final parent = issuer;
    if (parent == null) return verify(ownerKey, leaf.signedText, leaf.signature);
    if (!parent.usable(serverId, minEpoch, now) || revoked.contains(parent.serial)) return false;
    if (parent.role != ServerRole.admin || parent.permissions & Permission.manageRoles == 0) return false;
    if (leaf.role == ServerRole.admin || leaf.permissions & ~parent.permissions != 0) return false;
    if (!await verify(ownerKey, parent.signedText, parent.signature)) return false;
    return verify(parent.subjectPublicKey, leaf.signedText, leaf.signature);
  }
}
