import 'dart:convert';

import 'member_proof.dart';

class InviteLink {
  const InviteLink({required this.serverId, required this.token, required this.key, required this.ownerKey, required this.public, this.authorization});

  final String serverId;
  final String token;
  final String key;
  final String ownerKey;
  final bool public;
  final InviteAuthorization? authorization;

  static const prefix = 'nullpeer://server/';
  static const maxLength = 8192;

  String toLink() =>
      prefix +
      base64Url
          .encode(
            utf8.encode(
              jsonEncode({'v': 2, 's': serverId, 't': token, 'k': key, 'o': ownerKey, 'p': public, if (authorization != null) 'a': authorization!.toJson()}),
            ),
          )
          .replaceAll('=', '');

  static InviteLink? parse(String text) {
    final value = text.trim();
    final start = value.indexOf(prefix);
    if (start < 0 || value.length > maxLength) return null;
    final encoded = value.substring(start + prefix.length).split(RegExp(r'\s')).first;
    try {
      final json = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded))));
      if (json is! Map || json['v'] != 2) return null;
      final serverId = json['s'];
      final token = json['t'];
      final key = json['k'];
      final ownerKey = json['o'];
      final public = json['p'];
      if (serverId is! String || token is! String || key is! String || ownerKey is! String || public is! bool) return null;
      if (serverId.isEmpty || token.length < 16 || base64Decode(key).length != 32 || base64Decode(ownerKey).length != 32) return null;
      final rawAuthorization = json['a'];
      final authorization = rawAuthorization == null ? null : InviteAuthorization.fromJson(rawAuthorization);
      if (rawAuthorization != null && authorization == null) return null;
      if (!public && authorization == null) return null;
      return InviteLink(serverId: serverId, token: token, key: key, ownerKey: ownerKey, public: public, authorization: authorization);
    } on FormatException {
      return null;
    }
  }
}
