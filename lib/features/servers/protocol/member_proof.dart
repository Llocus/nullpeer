import 'certificate.dart';
import 'signatures.dart';

class JoinReceipt {
  const JoinReceipt({required this.serverId, required this.userId, required this.userPublicKey, required this.day, required this.signature});

  final String serverId;
  final String userId;
  final String userPublicKey;
  final String day;
  final String signature;

  String get signedText => 'nullpeer-join-v1|$serverId|$userId|$userPublicKey|$day';

  Map<String, dynamic> toJson() => {'server_id': serverId, 'user_id': userId, 'user_public_key': userPublicKey, 'day': day, 'signature': signature};

  static JoinReceipt? fromJson(Object? json) {
    if (json is! Map) return null;
    final values = [json['server_id'], json['user_id'], json['user_public_key'], json['day'], json['signature']];
    if (values.any((value) => value is! String || value.isEmpty)) return null;
    return JoinReceipt(
      serverId: values[0] as String,
      userId: values[1] as String,
      userPublicKey: values[2] as String,
      day: values[3] as String,
      signature: values[4] as String,
    );
  }
}

class InviteAuthorization {
  const InviteAuthorization({required this.serverId, required this.tokenHash, required this.expires, required this.signature, this.issuer});

  final String serverId;
  final String tokenHash;
  final int expires;
  final String signature;
  final CertificateChain? issuer;

  static String textFor(String serverId, String tokenHash, int expires) => 'nullpeer-invite-v1|$serverId|$tokenHash|$expires';

  String get signedText => textFor(serverId, tokenHash, expires);

  Map<String, dynamic> toJson() => {
    'server_id': serverId,
    'token_hash': tokenHash,
    'expires': expires,
    'signature': signature,
    if (issuer != null) 'issuer': issuer!.toJson(),
  };

  static InviteAuthorization? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['server_id'];
    final tokenHash = json['token_hash'];
    final expires = json['expires'];
    final signature = json['signature'];
    if (serverId is! String || tokenHash is! String || expires is! int || signature is! String) return null;
    final rawIssuer = json['issuer'];
    final issuer = rawIssuer == null ? null : CertificateChain.fromJson(rawIssuer);
    if (rawIssuer != null && issuer == null) return null;
    return InviteAuthorization(serverId: serverId, tokenHash: tokenHash, expires: expires, signature: signature, issuer: issuer);
  }
}

class MemberProof {
  const MemberProof(this.receipt, {this.invite});

  final JoinReceipt receipt;
  final InviteAuthorization? invite;

  String get userId => receipt.userId;

  String get publicKey => receipt.userPublicKey;

  Map<String, dynamic> toJson() => {'receipt': receipt.toJson(), if (invite != null) 'invite': invite!.toJson()};

  static MemberProof? fromJson(Object? json) {
    if (json is! Map) return null;
    final receipt = JoinReceipt.fromJson(json['receipt']);
    if (receipt == null) return null;
    if (json['invite'] == null) return MemberProof(receipt);
    final invite = InviteAuthorization.fromJson(json['invite']);
    return invite == null ? null : MemberProof(receipt, invite: invite);
  }

  Future<bool> valid({
    required String serverId,
    required bool public,
    required String ownerKey,
    required String receiptKey,
    required int minEpoch,
    required DateTime now,
    required Set<String> revoked,
    Verifier verify = verifySignature,
  }) async {
    final joined = receipt;
    if (joined.serverId != serverId || !await verify(receiptKey, joined.signedText, joined.signature)) return false;
    if (joined.userPublicKey == ownerKey || public) return true;
    final authorization = invite;
    if (authorization == null || authorization.serverId != serverId) return false;
    final day = DateTime.tryParse('${joined.day}T00:00:00Z');
    if (day == null || (authorization.expires != 0 && day.millisecondsSinceEpoch ~/ 1000 > authorization.expires)) return false;
    final chain = authorization.issuer;
    if (chain == null) return verify(ownerKey, authorization.signedText, authorization.signature);
    if (chain.certificate.permissions & Permission.createInvite == 0) return false;
    if (!await chain.valid(serverId: serverId, ownerKey: ownerKey, minEpoch: minEpoch, now: now, revoked: revoked, verify: verify)) return false;
    return verify(chain.certificate.subjectPublicKey, authorization.signedText, authorization.signature);
  }
}
