import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'signatures.dart';

final String genesisHash = '0' * 64;

class ChannelMessage {
  const ChannelMessage({
    required this.channel,
    required this.author,
    required this.device,
    required this.seq,
    required this.previous,
    required this.body,
    required this.signature,
  });

  final String channel;
  final String author;
  final String device;
  final int seq;
  final String previous;
  final String body;
  final String signature;

  static const maxBody = 64 << 10;
  static const maxBatch = 300;

  static String chainOf(String author, String device) => '$author|$device';

  static String textFor(String channel, String author, String device, int seq, String previous, String body) =>
      'nullpeer-message-v2|$channel|$author|$device|$seq|$previous|${sha256.convert(utf8.encode(body))}';

  String get chain => chainOf(author, device);

  String get signedText => textFor(channel, author, device, seq, previous, body);

  String get hash => sha256.convert(utf8.encode(signedText)).toString();

  Map<String, dynamic> toJson() => {'c': channel, 'a': author, 'd': device, 's': seq, 'p': previous, 'b': body, 'g': signature};

  static ChannelMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final channel = json['c'];
    final author = json['a'];
    final device = json['d'];
    final seq = json['s'];
    final previous = json['p'];
    final body = json['b'];
    final signature = json['g'];
    if (channel is! String || author is! String || device is! String || seq is! int || previous is! String || body is! String || signature is! String) {
      return null;
    }
    if (seq < 1 || body.length > maxBody || previous.length != 64 || device.isEmpty || device.length > 64 || device.contains('|') || author.contains('|')) {
      return null;
    }
    return ChannelMessage(channel: channel, author: author, device: device, seq: seq, previous: previous, body: body, signature: signature);
  }
}

class AuthorHead {
  const AuthorHead(this.seq, this.hash);

  final int seq;
  final String hash;
}

enum Verdict { accepted, duplicate, gap, forked, badSignature, notMember }

Future<Verdict> judge(ChannelMessage message, {required AuthorHead? head, required String? authorKey, Verifier verify = verifySignature}) async {
  if (authorKey == null) return Verdict.notMember;
  final have = head?.seq ?? 0;
  if (message.seq < have) return Verdict.duplicate;
  if (message.seq == have) return head != null && message.hash == head.hash ? Verdict.duplicate : Verdict.forked;
  if (message.seq > have + 1) return Verdict.gap;
  if (message.previous != (head?.hash ?? genesisHash)) return Verdict.forked;
  if (!await verify(authorKey, message.signedText, message.signature)) return Verdict.badSignature;
  return Verdict.accepted;
}

class RateLimit {
  RateLimit({this.capacity = 8, this.perSecond = 1});

  final double capacity;
  final double perSecond;
  final Map<String, (double, DateTime)> _buckets = {};

  bool allow(String key, DateTime now, {int cost = 1}) {
    final bucket = _buckets[key];
    var tokens = capacity;
    if (bucket != null) {
      final elapsed = now.difference(bucket.$2).inMicroseconds / 1e6;
      tokens = (bucket.$1 + (elapsed > 0 ? elapsed * perSecond : 0)).clamp(0, capacity).toDouble();
    }
    if (tokens < cost) {
      _buckets[key] = (tokens, now);
      return false;
    }
    _buckets[key] = (tokens - cost, now);
    return true;
  }
}
