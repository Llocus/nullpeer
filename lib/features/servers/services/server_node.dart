import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../../core/crypto/aead.dart';
import '../../../core/crypto/kdf.dart';
import '../../../core/storage/sealed_documents.dart';
import '../../chat/models/attachment.dart';
import '../../chat/models/message_content.dart';
import '../../library/models/library_item.dart';
import '../models/server.dart';
import '../protocol/certificate.dart';
import '../protocol/channel_message.dart';
import '../protocol/member_proof.dart';
import '../protocol/server_state.dart';
import '../protocol/signatures.dart';
import '../../../core/time/network_clock.dart';

abstract interface class ServerLink {
  String get userId;
  String get deviceId;
  Stream<String> get ready;
  Future<bool> send(String user, String type, Map<String, dynamic> body);
  void reach(Iterable<String> users);
  bool linked(String user);
}

class ServerFrames {
  ServerFrames._();

  static const hello = 'srv_hello';
  static const state = 'srv_state';
  static const want = 'srv_want';
  static const messages = 'srv_msgs';
  static const message = 'srv_msg';
  static const key = 'srv_key';
  static const voice = 'srv_voice';
  static const voiceSignal = 'srv_vsig';

  static const all = [hello, state, want, messages, message, key, voice, voiceSignal];
}

class VoicePresence {
  const VoicePresence({
    required this.userId,
    required this.deviceId,
    required this.channel,
    required this.at,
    this.micOff = false,
    this.deafened = false,
    this.camera = false,
    this.screen = false,
    this.signature = '',
  });

  final String userId;
  final String deviceId;
  final String channel;
  final int at;
  final bool micOff;
  final bool deafened;
  final bool camera;
  final bool screen;
  final String signature;

  String get key => '$userId|$deviceId';

  String signedText(String serverId) => 'nullpeer-voice-v1|$serverId|$userId|$deviceId|$channel|$micOff|$deafened|$camera|$screen|$at';

  Map<String, dynamic> toJson() => {
    'u': userId,
    'd': deviceId,
    'c': channel,
    't': at,
    if (micOff) 'm': true,
    if (deafened) 'f': true,
    if (camera) 'v': true,
    if (screen) 'x': true,
    'g': signature,
  };

  static VoicePresence? fromJson(Object? json) {
    if (json is! Map) return null;
    final userId = json['u'];
    final deviceId = json['d'];
    final channel = json['c'];
    final at = json['t'];
    final signature = json['g'];
    if (userId is! String || deviceId is! String || deviceId.isEmpty || deviceId.length > 64 || channel is! String || at is! int || signature is! String) {
      return null;
    }
    return VoicePresence(
      userId: userId,
      deviceId: deviceId,
      channel: channel,
      at: at,
      micOff: json['m'] == true,
      deafened: json['f'] == true,
      camera: json['v'] == true,
      screen: json['x'] == true,
      signature: signature,
    );
  }
}

class ServerNode {
  ServerNode({
    required this.config,
    required this.link,
    required this.documents,
    required this.signer,
    required this.peerSource,
    ServerState? initialState,
    DateTime Function()? now,
    this.verify = verifySignature,
    this.maintenanceEvery = const Duration(seconds: 15),
  }) : _state = initialState,
       _now = now ?? NetworkClock.now,
       _key = SecretKey(base64Decode(config.key));

  final ServerConfig config;
  final ServerLink link;
  final SealedDocuments documents;
  final Signer signer;
  final Future<List<String>> Function(int count) peerSource;
  final Verifier verify;
  final Duration maintenanceEvery;
  final DateTime Function() _now;
  final SecretKey _key;

  static const profileChannel = '_profile';
  static const minNeighbors = 3;
  static const targetNeighbors = 4;
  static const maxNeighbors = 6;
  static const onlineWindow = Duration(seconds: 70);
  static const peerQueryEvery = Duration(seconds: 30);

  ServerState? _state;
  final Map<String, MemberProof> _proofs = {};
  final Map<String, bool> _checkedProofs = {};
  final Map<String, Map<String, List<ChannelMessage>>> _logs = {};
  final Map<String, List<ServerPost>> _posts = {};
  final Map<String, Map<int, List<int>>> _channelKeys = {};
  final Map<String, List<ChannelMessage>> _sealed = {};
  final List<(String, Map<String, dynamic>)> _earlyKeys = [];
  final Map<String, VoicePresence> _voice = {};
  final _voiceSignals = StreamController<(String, Map<String, dynamic>)>.broadcast();
  VoicePresence? _myVoice;
  static const voiceRefresh = Duration(seconds: 20);
  static const voiceExpiry = Duration(seconds: 55);
  static const voiceClockSkew = Duration(minutes: 5);
  final Map<String, int> _heard = {};
  final Map<String, int> _read = {};
  final Map<String, DateTime> _neighbors = {};
  final Map<String, DateTime> _seen = {};
  final Set<String> _candidates = {};
  final RateLimit _live = RateLimit(capacity: 10, perSecond: 2);
  final _changes = StreamController<void>.broadcast();
  final _incomingPosts = StreamController<ServerPost>.broadcast();
  Timer? _maintenance;
  Timer? _save;
  DateTime? _lastPeerQuery;
  Duration _currentPeerQueryInterval = peerQueryEvery;
  static const _maxPeerQueryInterval = Duration(minutes: 5);
  bool _stopped = false;

  String get serverId => config.serverId;

  String get _documentName => 'server-$serverId';

  Stream<void> get changes => _changes.stream;

  Stream<ServerPost> get incomingPosts => _incomingPosts.stream;

  ServerState? get state => _state;

  bool get synced => _state != null;

  String get myId => link.userId;

  bool get isOwner => config.proof.publicKey == config.ownerKey;

  Set<String> get neighbors => _neighbors.keys.toSet();

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> start() async {
    _proofs[myId] = config.proof;
    final document = await documents.load(_documentName);
    if (document != null) {
      await _restore(document);
    } else if (_state != null) {
      await _persist();
    }
    _started = true;
    _changed();
    if (!_paused) _resume();
  }

  bool _started = false;
  bool _paused = false;

  bool get paused => _paused;

  set paused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (_stopped || !_started) return;
    if (value) {
      _maintenance?.cancel();
      _maintenance = null;
    } else {
      _resume();
    }
  }

  void _resume() {
    _maintenance?.cancel();
    _maintenance = Timer.periodic(maintenanceEvery, (_) => unawaited(maintain()));
    unawaited(maintain());
  }

  Future<void> persistNow() => _persist();

  Future<void> stop() async {
    _stopped = true;
    _maintenance?.cancel();
    if (_save != null) {
      _save!.cancel();
      await _persist();
    }
    await _changes.close();
    await _incomingPosts.close();
    await _voiceSignals.close();
  }

  Future<void> forget() async {
    await stop();
    await documents.delete(_documentName);
  }

  Future<void> _restore(Map<String, dynamic> document) async {
    final state = ServerState.fromJson(document['state']);
    if (state != null && state.serverId == serverId && (_state == null || state.version > _state!.version)) _state = state;
    final members = document['members'];
    if (members is Map) {
      for (final entry in members.entries) {
        final proof = MemberProof.fromJson(entry.value);
        if (proof != null && proof.userId == entry.key) {
          _proofs[proof.userId] = proof;
          _checkedProofs[proof.receipt.signature] = true;
        }
      }
    }
    final keys = document['keys'];
    if (keys is Map) {
      for (final channel in keys.entries) {
        final generations = channel.value;
        if (channel.key is! String || generations is! Map) continue;
        for (final generation in generations.entries) {
          final number = int.tryParse('${generation.key}');
          final value = generation.value;
          if (number == null || value is! String) continue;
          try {
            final bytes = base64Decode(value);
            if (bytes.length == 32) (_channelKeys[channel.key as String] ??= {})[number] = bytes;
          } on FormatException {
            continue;
          }
        }
      }
    }
    final read = document['read'];
    if (read is Map) {
      for (final entry in read.entries) {
        if (entry.key is String && entry.value is int) _read[entry.key as String] = entry.value as int;
      }
    }
    final logs = document['logs'];
    if (logs is! Map) return;
    for (final channel in logs.entries) {
      final authors = channel.value;
      if (channel.key is! String || authors is! Map) continue;
      for (final author in authors.entries) {
        final list = author.value;
        if (list is! List) continue;
        for (final item in list) {
          final message = ChannelMessage.fromJson(item);
          if (message == null || message.channel != channel.key || message.chain != author.key) continue;
          final head = _head(message.channel, message.chain);
          if (message.seq != (head?.seq ?? 0) + 1 || message.previous != (head?.hash ?? genesisHash)) continue;
          _append(message);
          await _decode(message);
        }
      }
    }
  }

  void _scheduleSave() {
    if (_stopped) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 800), () => unawaited(_persist()));
  }

  Future<void> _persist() async {
    _save = null;
    await documents.save(_documentName, {
      if (_state != null) 'state': _state!.toJson(),
      'members': {for (final entry in _proofs.entries) entry.key: entry.value.toJson()},
      'read': _read,
      'keys': {
        for (final channel in _channelKeys.entries) channel.key: {for (final key in channel.value.entries) '${key.key}': base64Encode(key.value)},
      },
      'logs': {
        for (final channel in _logs.entries)
          channel.key: {
            for (final author in channel.value.entries) author.key: [for (final message in author.value) message.toJson()],
          },
      },
    });
  }

  AuthorHead? _head(String channel, String chainKey) {
    final chain = _logs[channel]?[chainKey];
    if (chain == null || chain.isEmpty) return null;
    return AuthorHead(chain.last.seq, chain.last.hash);
  }

  Map<String, Map<String, int>> get _heads => {
    for (final channel in _logs.entries)
      channel.key: {
        for (final author in channel.value.entries)
          if (author.value.isNotEmpty) author.key: author.value.last.seq,
      },
  };

  void _append(ChannelMessage message) => ((_logs[message.channel] ??= {})[message.chain] ??= []).add(message);

  bool _banned(String userId) => _state?.bans.contains(userId) ?? false;

  Future<bool> _accept(MemberProof proof) async {
    if (_banned(proof.userId)) return false;
    final known = _proofs[proof.userId];
    if (known != null && known.receipt.signature == proof.receipt.signature) return true;
    final cached = _checkedProofs[proof.receipt.signature];
    final valid =
        cached ??
        await proof.valid(
          serverId: serverId,
          public: config.public,
          ownerKey: config.ownerKey,
          receiptKey: config.receiptKey,
          minEpoch: _state?.epoch ?? 0,
          now: _now(),
          revoked: {...?_state?.revoked},
          verify: verify,
        );
    _checkedProofs[proof.receipt.signature] = valid;
    if (!valid) return false;
    if (known != null && known.publicKey != proof.publicKey) return false;
    _proofs[proof.userId] = proof;
    _scheduleSave();
    return true;
  }

  String _context(String channel, String author, int seq, {int generation = 0}) =>
      'nullpeer-server-post-v1|$serverId|$channel|$author|$seq${generation > 0 ? '|$generation' : ''}';

  static final _sealedPattern = RegExp(r'^k(\d{1,9})\.(.+)$');

  Future<void> _decode(ChannelMessage message) async {
    var key = _key;
    var generation = 0;
    var body = message.body;
    final sealedMatch = _sealedPattern.firstMatch(body);
    if (sealedMatch != null) {
      generation = int.parse(sealedMatch.group(1)!);
      final channelKey = _channelKeys[message.channel]?[generation];
      if (channelKey == null) {
        (_sealed[message.channel] ??= []).add(message);
        return;
      }
      key = SecretKey(channelKey);
      body = sealedMatch.group(2)!;
    }
    final Map<String, dynamic> content;
    try {
      final decoded = jsonDecode(
        utf8.decode(await Aead.open(key, base64Decode(body), aad: utf8.encode(_context(message.channel, message.chain, message.seq, generation: generation)))),
      );
      if (decoded is! Map<String, dynamic>) return;
      content = decoded;
    } on SecretBoxAuthenticationError {
      return;
    } on FormatException {
      return;
    }
    final post = ServerPost.fromContent(content, id: message.hash, channel: message.channel, author: message.author, seq: message.seq);
    if (post != null) {
      (_posts[message.channel] ??= []).add(post);
      if (message.author != myId && !_incomingPosts.isClosed) _incomingPosts.add(post);
    }
  }

  Future<Verdict> _ingest(ChannelMessage message, {String from = ''}) async {
    if (_banned(message.author)) return Verdict.notMember;
    if (message.channel != profileChannel && _state != null && _state!.channel(message.channel) == null) return Verdict.notMember;
    final verdict = await judge(message, head: _head(message.channel, message.chain), authorKey: _proofs[message.author]?.publicKey, verify: verify);
    switch (verdict) {
      case Verdict.accepted:
        _append(message);
        await _decode(message);
        _scheduleSave();
        _changed();
      case Verdict.gap:
        if (from.isNotEmpty) {
          unawaited(
            link.send(from, ServerFrames.want, {
              's': serverId,
              'c': message.channel,
              'a': message.chain,
              'f': (_head(message.channel, message.chain)?.seq ?? 0) + 1,
            }),
          );
        }
      case Verdict.duplicate || Verdict.forked || Verdict.badSignature || Verdict.notMember:
        break;
    }
    return verdict;
  }

  Map<String, dynamic> _hello({bool reply = false}) => {
    's': serverId,
    'proof': config.proof.toJson(),
    'v': _state?.version ?? 0,
    'h': _heads,
    'n': _neighbors.keys.toList(),
    'k': {
      for (final entry in _channelKeys.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value.keys.reduce((a, b) => a > b ? a : b),
    },
    if (reply) 'r': true,
  };

  void peerReady(String user) {
    if (_stopped || _banned(user)) return;
    if (_candidates.contains(user) || _neighbors.containsKey(user) || _proofs.containsKey(user)) {
      unawaited(link.send(user, ServerFrames.hello, _hello()));
    }
  }

  Future<void> maintain() async {
    if (_stopped) return;
    final now = _now();
    for (final user in _neighbors.keys.toList()) {
      if (!link.linked(user) || _banned(user)) _neighbors.remove(user);
    }
    if (_neighbors.length > maxNeighbors) {
      final oldest = _neighbors.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final entry in oldest.take(_neighbors.length - maxNeighbors)) {
        _neighbors.remove(entry.key);
      }
    }
    for (final user in _neighbors.keys) {
      unawaited(link.send(user, ServerFrames.hello, _hello()));
    }
    final mine = _myVoice;
    if (mine != null && mine.channel.isNotEmpty && now.millisecondsSinceEpoch - mine.at >= voiceRefresh.inMilliseconds - 1000) {
      await announceVoice(channel: mine.channel, micOff: mine.micOff, deafened: mine.deafened, camera: mine.camera, screen: mine.screen);
    }
    if (!_neighbors.containsKey(myId)) {
      _candidates.add(myId);
      link.reach([myId]);
      if (link.linked(myId)) peerReady(myId);
    }
    final others = _neighbors.keys.where((user) => user != myId).length;
    if (others < minNeighbors && (_lastPeerQuery == null || now.difference(_lastPeerQuery!) >= _currentPeerQueryInterval)) {
      _lastPeerQuery = now;
      try {
        final peers = (await peerSource(targetNeighbors - others)).where((peer) => peer != myId && !_banned(peer)).toList();
        if (peers.isEmpty) {
          final nextSeconds = (_currentPeerQueryInterval.inSeconds * 2).clamp(peerQueryEvery.inSeconds, _maxPeerQueryInterval.inSeconds);
          _currentPeerQueryInterval = Duration(seconds: nextSeconds);
        } else {
          _currentPeerQueryInterval = peerQueryEvery;
          _candidates.addAll(peers);
          link.reach(peers);
          for (final peer in peers) {
            if (link.linked(peer)) peerReady(peer);
          }
        }
      } on Exception {
        _lastPeerQuery = now;
        final nextSeconds = (_currentPeerQueryInterval.inSeconds * 2).clamp(peerQueryEvery.inSeconds, _maxPeerQueryInterval.inSeconds);
        _currentPeerQueryInterval = Duration(seconds: nextSeconds);
      }
    }
    _changed();
  }

  void addCandidates(Iterable<String> peers) {
    _currentPeerQueryInterval = peerQueryEvery;
    final fresh = peers.where((peer) => peer != myId).toList();
    _candidates.addAll(fresh);
    link.reach(fresh);
    for (final peer in fresh) {
      if (link.linked(peer)) peerReady(peer);
    }
  }

  bool _trusted(String sender) => _neighbors.containsKey(sender) || (_proofs.containsKey(sender) && !_banned(sender));

  Future<void> onFrame(String sender, String type, Map<String, dynamic> body) async {
    if (_stopped || body['s'] != serverId) return;
    switch (type) {
      case ServerFrames.hello:
        await _onHello(sender, body);
      case ServerFrames.state:
        if (_trusted(sender)) await _onState(sender, body['state']);
      case ServerFrames.want:
        if (_trusted(sender)) await _onWant(sender, body);
      case ServerFrames.messages:
        if (_trusted(sender)) await _onMessages(sender, body);
      case ServerFrames.message:
        if (_trusted(sender)) await _onLive(sender, body);
      case ServerFrames.key:
        if (_trusted(sender)) await _onKey(sender, body);
      case ServerFrames.voice:
        if (_trusted(sender)) await _onVoice(sender, body);
      case ServerFrames.voiceSignal:
        if (_trusted(sender) && body['to'] == link.deviceId && !_voiceSignals.isClosed) _voiceSignals.add((sender, body));
    }
  }

  Future<void> _onHello(String sender, Map<String, dynamic> body) async {
    final proof = MemberProof.fromJson(body['proof']);
    if (proof == null || proof.userId != sender || !await _accept(proof)) return;
    final now = _now();
    final isNew = !_neighbors.containsKey(sender);
    _neighbors[sender] = now;
    _seen[sender] = now;
    final around = body['n'];
    if (around is List) {
      for (final user in around.whereType<String>()) {
        if (_proofs.containsKey(user)) _seen[user] = now;
      }
    }
    if (body['r'] != true && isNew) unawaited(link.send(sender, ServerFrames.hello, _hello(reply: true)));
    final version = body['v'];
    final current = _state;
    if (current != null && version is int && version < current.version) {
      unawaited(link.send(sender, ServerFrames.state, {'s': serverId, 'state': current.toJson()}));
    }
    final held = body['k'];
    _shareKeys(sender, held is Map ? held : const {});
    if (isNew) {
      for (final presence in voiceParticipants.expand((entry) => entry)) {
        unawaited(link.send(sender, ServerFrames.voice, _voiceFrame(presence)));
      }
    }
    final heads = body['h'];
    if (heads is Map) {
      for (final channel in heads.entries) {
        final authors = channel.value;
        if (channel.key is! String || authors is! Map) continue;
        for (final author in authors.entries) {
          final theirs = author.value;
          if (author.key is! String || theirs is! int) continue;
          final mine = _head(channel.key as String, author.key as String)?.seq ?? 0;
          if (theirs > mine) {
            unawaited(link.send(sender, ServerFrames.want, {'s': serverId, 'c': channel.key, 'a': author.key, 'f': mine + 1}));
          }
        }
      }
    }
    _changed();
  }

  Future<void> _onState(String sender, Object? raw) async {
    final incoming = ServerState.fromJson(raw);
    final current = _state;
    if (incoming == null || incoming.serverId != serverId || (current != null && incoming.version <= current.version)) return;
    if (!await incoming.validFor(ownerKey: config.ownerKey, current: current, now: _now(), verify: verify)) return;
    _state = incoming;
    for (final user in incoming.bans) {
      _neighbors.remove(user);
    }
    _shareWithNewlyAdmitted(current);
    final early = [..._earlyKeys];
    _earlyKeys.clear();
    for (final (from, frame) in early) {
      await _onKey(from, frame);
    }
    _scheduleSave();
    _changed();
    for (final user in _neighbors.keys) {
      if (user != sender) unawaited(link.send(user, ServerFrames.state, {'s': serverId, 'state': incoming.toJson()}));
    }
  }

  Future<void> _onWant(String sender, Map<String, dynamic> body) async {
    final channel = body['c'];
    final author = body['a'];
    final from = body['f'];
    if (channel is! String || author is! String || from is! int || from < 1) return;
    final chain = _logs[channel]?[author];
    if (chain == null || chain.length < from) return;
    final writer = author.split('|').first;
    final batch = chain.sublist(from - 1, (from - 1 + ChannelMessage.maxBatch).clamp(0, chain.length));
    final proof = _proofs[writer];
    await link.send(sender, ServerFrames.messages, {
      's': serverId,
      'm': [for (final message in batch) message.toJson()],
      if (proof != null) 'p': {writer: proof.toJson()},
    });
  }

  Future<void> _acceptProofs(Object? raw) async {
    if (raw is! Map) return;
    for (final entry in raw.entries.take(50)) {
      final proof = MemberProof.fromJson(entry.value);
      if (proof != null && proof.userId == entry.key && !_proofs.containsKey(proof.userId)) await _accept(proof);
    }
  }

  Future<void> _onMessages(String sender, Map<String, dynamic> body) async {
    await _acceptProofs(body['p']);
    final list = body['m'];
    if (list is! List) return;
    for (final item in list.take(ChannelMessage.maxBatch)) {
      final message = ChannelMessage.fromJson(item);
      if (message == null) continue;
      final verdict = await _ingest(message, from: sender);
      if (verdict == Verdict.gap || verdict == Verdict.forked || verdict == Verdict.badSignature) break;
    }
  }

  Future<void> _onLive(String sender, Map<String, dynamic> body) async {
    await _acceptProofs(body['p']);
    final message = ChannelMessage.fromJson(body['m']);
    if (message == null || !_live.allow(message.author, _now())) return;
    if (message.channel != profileChannel && (_state?.mutedAt(message.author, _now()) ?? false)) return;
    if (await _ingest(message, from: sender) == Verdict.accepted) _forward(message, except: {sender, message.author});
  }

  void _forward(ChannelMessage message, {Set<String> except = const {}}) {
    final proof = _proofs[message.author];
    for (final user in _neighbors.keys) {
      if (except.contains(user)) continue;
      unawaited(
        link.send(user, ServerFrames.message, {
          's': serverId,
          'm': message.toJson(),
          if (proof != null) 'p': {message.author: proof.toJson()},
        }),
      );
    }
  }

  Future<ServerPost?> _publish(String channel, ServerPost Function(int seq) build) async {
    if (_banned(myId)) return null;
    final mine = ChannelMessage.chainOf(myId, link.deviceId);
    final head = _head(channel, mine);
    final seq = (head?.seq ?? 0) + 1;
    final post = build(seq);
    final generation = _state?.channel(channel)?.keyGeneration ?? 0;
    final channelKey = generation > 0 ? (_channelKeys[channel]?[generation]) : null;
    if (generation > 0 && channelKey == null) return null;
    final sealed = await Aead.seal(
      channelKey == null ? _key : SecretKey(channelKey),
      utf8.encode(jsonEncode(post.contentJson())),
      aad: utf8.encode(_context(channel, mine, seq, generation: generation)),
    );
    final body = generation > 0 ? 'k$generation.${base64Encode(sealed)}' : base64Encode(sealed);
    final previous = head?.hash ?? genesisHash;
    final signature = await signer(ChannelMessage.textFor(channel, myId, link.deviceId, seq, previous, body));
    final message = ChannelMessage(channel: channel, author: myId, device: link.deviceId, seq: seq, previous: previous, body: body, signature: signature);
    if (await _ingest(message) != Verdict.accepted) return null;
    _forward(message);
    return _posts[channel]?.where((item) => item.id == message.hash).lastOrNull;
  }

  ServerPost _post(
    String channel,
    int seq,
    PostKind kind, {
    String text = '',
    Attachment? attachment,
    MessageContent? content,
    List<int> choices = const [],
    String replyTo = '',
    String target = '',
    String emoji = '',
    String photo = '',
    MediaNotes? notes,
  }) => ServerPost(
    id: '',
    channel: channel,
    author: myId,
    seq: seq,
    kind: kind,
    at: _now().millisecondsSinceEpoch,
    text: text,
    attachment: attachment,
    content: content,
    choices: choices,
    replyTo: replyTo,
    target: target,
    emoji: emoji,
    photo: photo,
    notes: notes,
  );

  Future<ServerPost?> send(String channel, {String text = '', Attachment? attachment, MessageContent? content, String replyTo = ''}) {
    final clean = text.trim();
    final kind = _state?.channel(channel)?.kind;
    final roomActivity = kind == ChannelKind.voice && content is ActivityContent && clean.isEmpty && attachment == null && replyTo.isEmpty;
    if ((clean.isEmpty && attachment == null && content == null) || clean.length > ServerPost.maxText || (kind != ChannelKind.text && !roomActivity)) {
      return Future.value();
    }
    if (content != null && (content.needsImage != (attachment != null) || (content is LocationContent && content.live))) return Future.value();
    if (roomActivity && !voiceIn(channel).any((presence) => presence.userId == myId)) return Future.value();
    if (!canWrite(channel)) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.text, text: clean, attachment: attachment, content: content, replyTo: replyTo));
  }

  Future<ServerPost?> vote(String channel, String target, List<int> choices) {
    final poll = messages(channel).where((message) => message.id == target && !message.deleted).firstOrNull?.content;
    if (poll is! PollContent || poll.sanitize(choices) == null || !canWrite(channel)) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.vote, target: target, choices: poll.sanitize(choices)!));
  }

  Future<ServerPost?> edit(String channel, String target, String text) {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > ServerPost.maxText) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.edit, text: clean, target: target));
  }

  Future<ServerPost?> delete(String channel, String target) => _publish(channel, (seq) => _post(channel, seq, PostKind.delete, target: target));

  Future<ServerPost?> react(String channel, String target, String emoji, {required bool on}) {
    if (emoji.isEmpty || emoji.length > ServerPost.maxEmoji) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.react, target: target, emoji: emoji, text: on ? '' : '-'));
  }

  Future<ServerPost?> setNickname(String nickname) => setProfile(nickname: nickname);

  Future<ServerPost?> setProfile({String? nickname, String? photo}) {
    final clean = (nickname ?? myNickname).trim();
    final image = photo ?? photoOf(myId);
    if (clean.length > ServerMember.maxNickname || image.length > ServerPost.maxPhoto) return Future.value();
    if (clean == myNickname && image == photoOf(myId) && _profileOf(myId) != null) return Future.value();
    return _publish(profileChannel, (seq) => _post(profileChannel, seq, PostKind.profile, text: clean, photo: image));
  }

  ServerPost? _profileOf(String userId) {
    ServerPost? latest;
    for (final post in _posts[profileChannel] ?? const <ServerPost>[]) {
      if (post.author == userId && post.kind == PostKind.profile && (latest == null || post.at >= latest.at)) latest = post;
    }
    return latest;
  }

  String nicknameOf(String userId) => _profileOf(userId)?.text ?? '';

  String photoOf(String userId) => _profileOf(userId)?.photo ?? '';

  String get myNickname => nicknameOf(myId);

  List<ServerChannel> get channels => _state?.channels ?? const [];

  ServerRole roleOf(String userId) {
    final proof = _proofs[userId];
    if (proof != null && proof.publicKey == config.ownerKey) return ServerRole.owner;
    final chain = _state?.roleOf(userId);
    if (chain == null || chain.certificate.subjectPublicKey != proof?.publicKey || _state!.revoked.contains(chain.certificate.serial)) return ServerRole.member;
    return chain.certificate.role;
  }

  int permissionsOf(String userId) {
    final role = roleOf(userId);
    if (role == ServerRole.owner) return Permission.all;
    if (role == ServerRole.member) return 0;
    return _state?.roleOf(userId)?.certificate.permissions ?? 0;
  }

  CertificateChain? get myChain => roleOf(myId) == ServerRole.owner || roleOf(myId) == ServerRole.member ? null : _state?.roleOf(myId);

  bool can(int permission) => permissionsOf(myId) & permission != 0;

  bool outranks(String userId) => userId != myId && roleOf(myId).index > roleOf(userId).index;

  bool admits(ServerChannel channel, String userId) => channel.admits(roleOf(userId), _state?.memberRoles[userId]);

  CustomRole? customRoleOf(String userId) => _state?.customRoleOf(userId);

  List<CustomRole> get customRoles => _state?.customRoles ?? const [];

  bool canRead(String channel) {
    final found = _state?.channel(channel);
    return found != null && admits(found, myId);
  }

  int? mutedUntil(String userId) {
    final until = _state?.mutes[userId];
    return until != null && until > _now().millisecondsSinceEpoch ~/ 1000 ? until : null;
  }

  bool canWrite(String channel) {
    final found = _state?.channel(channel);
    if (found == null || !admits(found, myId) || mutedUntil(myId) != null) return false;
    return found.keyGeneration == 0 || _channelKeys[channel]?[found.keyGeneration] != null;
  }

  Duration slowModeWait(String channel) {
    final found = _state?.channel(channel);
    if (found == null || found.slowMode == 0 || can(Permission.manageChannels) || can(Permission.deleteMessages)) return Duration.zero;
    final last = (_posts[channel] ?? const <ServerPost>[]).where((post) => post.author == myId && post.kind == PostKind.text).lastOrNull;
    if (last == null) return Duration.zero;
    final wait = last.at + found.slowMode * 1000 - _now().millisecondsSinceEpoch;
    return wait > 0 ? Duration(milliseconds: wait) : Duration.zero;
  }

  bool managesMedia(String userId) => roleOf(userId).index >= ServerRole.moderator.index;

  bool get canManageMedia => managesMedia(myId);

  List<ServerMessage> messages(String channel) {
    final posts = _posts[channel];
    if (posts == null) return const [];
    final media = _state?.channel(channel)?.kind == ChannelKind.media;
    final byId = <String, ServerPost>{};
    final edits = <String, List<ServerPost>>{};
    final deleters = <String, Set<String>>{};
    final reactions = <String, Map<String, Set<String>>>{};
    final votes = <String, Map<String, ServerPost>>{};
    for (final post in posts) {
      switch (post.kind) {
        case PostKind.text:
          if (media && (post.attachment == null || !managesMedia(post.author))) continue;
          byId[post.id] = post;
        case PostKind.edit:
          (edits[post.target] ??= []).add(post);
        case PostKind.delete:
          (deleters[post.target] ??= {}).add(post.author);
        case PostKind.react:
          final users = (reactions[post.target] ??= {})[post.emoji] ??= {};
          post.text == '-' ? users.remove(post.author) : users.add(post.author);
        case PostKind.vote:
          final ballots = votes[post.target] ??= {};
          if ((ballots[post.author]?.at ?? -1) <= post.at) ballots[post.author] = post;
        case PostKind.profile:
          break;
      }
    }
    final result = <ServerMessage>[];
    for (final post in byId.values) {
      final removed = (deleters[post.id] ?? const <String>{}).any(
        (user) => user == post.author || permissionsOf(user) & Permission.deleteMessages != 0 || (media && managesMedia(user)),
      );
      ServerPost? edit;
      for (final candidate in edits[post.id] ?? const <ServerPost>[]) {
        final allowed = candidate.author == post.author || (media && managesMedia(candidate.author));
        if (allowed && (media ? candidate.notes != null : candidate.notes == null) && (edit == null || edit.at <= candidate.at)) edit = candidate;
      }
      result.add(
        ServerMessage(
          post: post,
          text: removed ? null : (edit != null && !media ? edit.text : post.text),
          attachment: removed ? null : post.attachment,
          content: removed ? null : _tallied(post.content, votes[post.id]),
          notes: edit?.notes ?? post.notes ?? const MediaNotes(),
          edited: edit != null && !removed,
          deleted: removed,
          reactions: {
            for (final entry in (reactions[post.id] ?? const <String, Set<String>>{}).entries)
              if (entry.value.isNotEmpty) entry.key: entry.value,
          },
        ),
      );
    }
    result.sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.id.compareTo(b.id));
    return result;
  }

  MessageContent? _tallied(MessageContent? content, Map<String, ServerPost>? ballots) {
    if (content is! PollContent || ballots == null) return content;
    var poll = content;
    for (final ballot in ballots.values) {
      final choices = poll.sanitize(ballot.choices);
      if (choices != null) poll = poll.withVote(ballot.author, choices);
    }
    return poll;
  }

  List<ServerMessage> mediaItems(String channel) => [
    for (final message in messages(channel))
      if (!message.deleted && message.attachment != null) message,
  ];

  Future<ServerPost?> addMedia(String channel, Attachment attachment, MediaNotes notes) {
    if (_state?.channel(channel)?.kind != ChannelKind.media || !canManageMedia || !canWrite(channel)) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.text, attachment: attachment, notes: notes));
  }

  Future<ServerPost?> editMedia(String channel, String target, MediaNotes notes) {
    if (_state?.channel(channel)?.kind != ChannelKind.media || !canManageMedia || !canWrite(channel)) return Future.value();
    return _publish(channel, (seq) => _post(channel, seq, PostKind.edit, target: target, notes: notes));
  }

  int unread(String channel) {
    if (_state?.channel(channel)?.kind != ChannelKind.text) return 0;
    final since = _read[channel] ?? 0;
    return (_posts[channel] ?? const <ServerPost>[]).where((post) => post.kind == PostKind.text && post.author != myId && post.at > since).length;
  }

  int get unreadTotal => channels.fold(0, (sum, channel) => sum + unread(channel.id));

  void markRead(String channel) {
    final latest = (_posts[channel] ?? const <ServerPost>[]).fold(0, (value, post) => post.at > value ? post.at : value);
    if ((_read[channel] ?? 0) >= latest) return;
    _read[channel] = latest;
    _scheduleSave();
    _changed();
  }

  ServerMember? memberOf(String userId) {
    final proof = _proofs[userId];
    if (proof == null || _banned(userId)) return null;
    final seen = _seen[userId];
    final profile = _profileOf(userId);
    return ServerMember(
      userId: userId,
      publicKey: proof.publicKey,
      nickname: profile?.text ?? '',
      photo: profile?.photo ?? '',
      online: userId == myId || (seen != null && _now().difference(seen) < onlineWindow),
      owner: proof.publicKey == config.ownerKey,
    );
  }

  List<ServerMember> get members {
    final result = [for (final userId in _proofs.keys) ?memberOf(userId)];
    result.sort((a, b) {
      if (a.online != b.online) return a.online ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return result;
  }

  Future<bool> changeState(ServerState Function(ServerState current) change) async {
    final current = _state;
    final chain = myChain;
    if (current == null || (!isOwner && chain == null)) return false;
    final draft = change(current);
    final signed = isOwner
        ? draft.signedBy(config.ownerKey, await signer(draft.signedText))
        : draft.signedBy(config.proof.publicKey, await signer(draft.signedText), chain: chain);
    if (!await signed.validFor(ownerKey: config.ownerKey, current: current, now: _now(), verify: verify)) return false;
    _state = signed;
    for (final user in signed.bans) {
      _neighbors.remove(user);
    }
    _shareWithNewlyAdmitted(current);
    _scheduleSave();
    _changed();
    for (final user in _neighbors.keys) {
      unawaited(link.send(user, ServerFrames.state, {'s': serverId, 'state': signed.toJson()}));
    }
    return true;
  }

  static String _newId(int bytes) => [for (final byte in Kdf.randomBytes(bytes)) byte.toRadixString(16).padLeft(2, '0')].join();

  bool _eligible(String userId, ServerChannel channel) => admits(channel, userId) && !_banned(userId);

  void _shareWithNewlyAdmitted(ServerState? before) {
    if (before == null) return;
    for (final user in _neighbors.keys) {
      final gained = channels.any((channel) {
        final old = before.channel(channel.id);
        final wasAdmitted = old != null && old.admits(before.rankOf(user), before.memberRoles[user]);
        return channel.keyGeneration > 0 && admits(channel, user) && !wasAdmitted;
      });
      if (gained) _shareKeys(user, const {});
    }
  }

  void _shareKeys(String user, Map<dynamic, dynamic> held) {
    final current = _state;
    if (current == null) return;
    for (final channel in current.channels.where((channel) => channel.keyGeneration > 0)) {
      final mine = _channelKeys[channel.id];
      if (mine == null || !_eligible(user, channel) || !_eligible(myId, channel)) continue;
      final theirs = held[channel.id];
      final have = theirs is int ? theirs : 0;
      final missing = {
        for (final entry in mine.entries)
          if (entry.key > have) '${entry.key}': base64Encode(entry.value),
      };
      if (missing.isNotEmpty) unawaited(link.send(user, ServerFrames.key, {'s': serverId, 'c': channel.id, 'g': missing}));
    }
  }

  Future<void> _onKey(String sender, Map<String, dynamic> body) async {
    final channelId = body['c'];
    final generations = body['g'];
    final channel = channelId is String ? _state?.channel(channelId) : null;
    if (generations is! Map) return;
    final ahead = generations.keys.map((key) => int.tryParse('$key') ?? 0).fold(0, (a, b) => a > b ? a : b);
    if (channel == null || ahead > channel.keyGeneration) {
      if (_earlyKeys.length < 32) _earlyKeys.add((sender, body));
      return;
    }
    if (!_eligible(myId, channel)) {
      if (_earlyKeys.length < 32) _earlyKeys.add((sender, body));
      return;
    }
    if (!_eligible(sender, channel)) return;
    var added = false;
    for (final entry in generations.entries.take(64)) {
      final number = int.tryParse('${entry.key}');
      final value = entry.value;
      if (number == null || number < 1 || number > channel.keyGeneration || value is! String) continue;
      final List<int> bytes;
      try {
        bytes = base64Decode(value);
      } on FormatException {
        continue;
      }
      if (bytes.length != 32 || _channelKeys[channel.id]?[number] != null) continue;
      (_channelKeys[channel.id] ??= {})[number] = bytes;
      added = true;
    }
    if (!added) return;
    final waiting = _sealed.remove(channel.id) ?? const <ChannelMessage>[];
    for (final message in waiting) {
      await _decode(message);
    }
    _scheduleSave();
    _changed();
    for (final user in _neighbors.keys) {
      if (user != sender) _shareKeys(user, const {});
    }
  }

  ServerState _rotated(ServerState next, Iterable<String> channelIds) {
    final ids = channelIds.toSet();
    return next.withChannels([
      for (final channel in next.channels)
        if (ids.contains(channel.id) && channel.restricted && admits(channel, myId)) channel.copyWith(keyGeneration: channel.keyGeneration + 1) else channel,
    ]);
  }

  Future<bool> _changeWithKeys(ServerState Function(ServerState current) change) async {
    final before = {for (final channel in channels) channel.id: channel.keyGeneration};
    final fresh = <String, (int, List<int>)>{};
    final ok = await changeState((current) {
      final next = change(current);
      for (final channel in next.channels) {
        if (channel.keyGeneration > (before[channel.id] ?? 0)) fresh[channel.id] = (channel.keyGeneration, Kdf.randomBytes(32));
      }
      return next;
    });
    if (!ok) return false;
    for (final entry in fresh.entries) {
      (_channelKeys[entry.key] ??= {})[entry.value.$1] = entry.value.$2;
    }
    if (fresh.isNotEmpty) {
      _scheduleSave();
      for (final user in _neighbors.keys) {
        _shareKeys(user, const {});
      }
    }
    return true;
  }

  Future<bool> createChannel(
    String name, {
    ChannelKind kind = ChannelKind.text,
    String category = '',
    ServerRole minRole = ServerRole.member,
    List<String> roles = const [],
  }) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > ServerChannel.maxName || !can(Permission.manageChannels)) return Future.value(false);
    final channel = ServerChannel(
      id: _newId(6),
      name: kind == ChannelKind.text ? clean.toLowerCase().replaceAll(RegExp(r'\s+'), '-') : clean,
      kind: kind,
      category: category.trim(),
      minRole: minRole,
      keyGeneration: minRole == ServerRole.member ? 0 : 1,
      roles: minRole == ServerRole.member ? const [] : roles,
    );
    return _changeWithKeys((current) => current.next(channels: [...current.channels, channel]));
  }

  Future<bool> updateChannel(String id, {String? name, String? category, int? slowMode, ServerRole? minRole, List<String>? roles}) {
    final found = _state?.channel(id);
    if (found == null || !can(Permission.manageChannels)) return Future.value(false);
    final role = minRole ?? found.minRole;
    final allowed = role == ServerRole.member ? const <String>[] : (roles ?? found.roles);
    final narrowed = role != found.minRole || found.roles.any((item) => !allowed.contains(item));
    final generation = role == ServerRole.member ? 0 : (narrowed || found.keyGeneration == 0 ? found.keyGeneration + 1 : found.keyGeneration);
    final cleanName = name?.trim();
    final updated = found.copyWith(
      name: cleanName == null || cleanName.isEmpty
          ? null
          : (found.kind == ChannelKind.text ? cleanName.toLowerCase().replaceAll(RegExp(r'\s+'), '-') : cleanName),
      category: category?.trim(),
      slowMode: slowMode,
      minRole: role,
      keyGeneration: generation,
      roles: allowed,
    );
    return _changeWithKeys((current) => current.next(channels: [for (final channel in current.channels) channel.id == id ? updated : channel]));
  }

  Future<bool> renameCategory(String from, String to) {
    final clean = to.trim();
    if (from.isEmpty || clean.isEmpty || clean.length > ServerChannel.maxName || !can(Permission.manageChannels)) return Future.value(false);
    if (!channels.any((channel) => channel.category == from)) return Future.value(false);
    return changeState(
      (current) => current.next(channels: [for (final channel in current.channels) channel.category == from ? channel.copyWith(category: clean) : channel]),
    );
  }

  Future<bool> moveChannel(String id, int offset) {
    final list = [...channels];
    final index = list.indexWhere((channel) => channel.id == id);
    final target = index + offset;
    if (index < 0 || target < 0 || target >= list.length || !can(Permission.manageChannels)) return Future.value(false);
    final moved = list.removeAt(index);
    list.insert(target, moved);
    return changeState((current) => current.next(channels: list));
  }

  Future<bool> removeChannel(String id) {
    if (!can(Permission.manageChannels) ||
        channels.where((channel) => channel.kind == ChannelKind.text).length <= 1 && _state?.channel(id)?.kind == ChannelKind.text) {
      return Future.value(false);
    }
    return changeState((current) => current.next(channels: current.channels.where((channel) => channel.id != id).toList()));
  }

  Future<bool> saveCustomRole({String? id, required String name, required int color}) {
    final clean = name.trim();
    final current = _state;
    if (current == null || clean.isEmpty || clean.length > CustomRole.maxName || !customRoleColors.contains(color) || !can(Permission.manageRoles)) {
      return Future.value(false);
    }
    if (id == null && current.customRoles.length >= CustomRole.maxRoles) return Future.value(false);
    final role = CustomRole(id: id ?? _newId(5), name: clean, color: color);
    final roles = id == null ? [...current.customRoles, role] : [for (final item in current.customRoles) item.id == id ? role : item];
    return changeState((current) => current.next(customRoles: roles));
  }

  Future<bool> deleteCustomRole(String id) {
    final current = _state;
    if (current == null || !can(Permission.manageRoles) || !current.customRoles.any((role) => role.id == id)) return Future.value(false);
    final holders = {
      for (final entry in current.memberRoles.entries)
        if (entry.value == id) entry.key,
    };
    final lostAccess = [
      for (final channel in current.channels)
        if (channel.keyGeneration > 0 && channel.roles.contains(id) && holders.any((user) => !channel.allows(roleOf(user)))) channel.id,
    ];
    return _changeWithKeys(
      (current) => _rotated(
        current.next(
          customRoles: current.customRoles.where((role) => role.id != id).toList(),
          memberRoles: {
            for (final entry in current.memberRoles.entries)
              if (entry.value != id) entry.key: entry.value,
          },
        ),
        lostAccess,
      ),
    );
  }

  Future<bool> assignCustomRole(String userId, String? roleId) {
    final current = _state;
    if (current == null || !can(Permission.manageRoles) || !outranks(userId) || !_proofs.containsKey(userId)) return Future.value(false);
    if (roleId != null && !current.customRoles.any((role) => role.id == roleId)) return Future.value(false);
    if (current.memberRoles[userId] == roleId) return Future.value(true);
    final lostAccess = [
      for (final channel in current.channels)
        if (channel.keyGeneration > 0 && admits(channel, userId) && !channel.admits(roleOf(userId), roleId)) channel.id,
    ];
    final roles = {...current.memberRoles}..remove(userId);
    if (roleId != null) roles[userId] = roleId;
    return _changeWithKeys((current) => _rotated(current.next(memberRoles: roles), lostAccess));
  }

  Future<bool> setRequireNickname(bool value) => isOwner ? changeState((current) => current.next(requireNickname: value)) : Future.value(false);

  int get grantablePermissions => isOwner ? Permission.all : permissionsOf(myId);

  Future<(bool, CertificateChain?)> setRole(String userId, ServerRole role, {int? permissions}) async {
    final current = _state;
    final proof = _proofs[userId];
    if (current == null || proof == null || role == ServerRole.owner || userId == myId || !can(Permission.manageRoles)) return (false, null);
    final mine = roleOf(myId);
    final theirs = roleOf(userId);
    if (!isOwner && (role.index >= mine.index || theirs.index >= mine.index)) return (false, null);
    final previous = current.roleOf(userId);
    CertificateChain? granted;
    if (role != ServerRole.member) {
      final certificate = Certificate(
        serverId: serverId,
        subject: userId,
        subjectPublicKey: proof.publicKey,
        role: role,
        permissions: (permissions ?? (role == ServerRole.admin ? Permission.admin : Permission.moderator)) & grantablePermissions,
        epoch: current.epoch,
        serial: _newId(12),
        expires: 0,
      );
      final signed = certificate.signedWith(await signer(certificate.signedText));
      granted = isOwner ? CertificateChain(signed) : CertificateChain(signed, issuer: myChain!.certificate);
    }
    final lostAccess = [
      for (final channel in current.channels)
        if (channel.keyGeneration > 0 && admits(channel, userId) && !channel.admits(role, current.memberRoles[userId])) channel.id,
    ];
    final ok = await _changeWithKeys(
      (current) => _rotated(
        current.next(
          roles: [...current.roles.where((chain) => chain.certificate.subject != userId), ?granted],
          revoked: [...current.revoked, if (previous != null) previous.certificate.serial],
        ),
        lostAccess,
      ),
    );
    return (ok, previous);
  }

  Future<bool> ban(String userId) async {
    if (!can(Permission.kick) || !outranks(userId)) return false;
    final current = _state;
    if (current == null) return false;
    final previous = current.roleOf(userId);
    final lostAccess = [
      for (final channel in current.channels)
        if (channel.keyGeneration > 0 && admits(channel, userId)) channel.id,
    ];
    return _changeWithKeys(
      (current) => _rotated(
        current.next(
          bans: {...current.bans, userId}.toList(),
          roles: previous == null ? null : current.roles.where((chain) => chain.certificate.subject != userId).toList(),
          revoked: previous == null ? null : [...current.revoked, previous.certificate.serial],
        ),
        lostAccess,
      ),
    );
  }

  Future<bool> unban(String userId) {
    if (!can(Permission.kick)) return Future.value(false);
    return changeState((current) => current.next(bans: current.bans.where((user) => user != userId).toList()));
  }

  Future<bool> mute(String userId, Duration? duration) {
    if (!can(Permission.mute) || !outranks(userId)) return Future.value(false);
    final now = _now().millisecondsSinceEpoch ~/ 1000;
    return changeState((current) {
      final mutes = {
        for (final entry in current.mutes.entries)
          if (entry.value > now && entry.key != userId) entry.key: entry.value,
      };
      if (duration != null) mutes[userId] = now + duration.inSeconds;
      return current.next(mutes: mutes);
    });
  }

  List<String> get bannedUsers => _state?.bans ?? const [];

  Set<String> get blobIds => {
    for (final channel in _posts.keys)
      for (final message in messages(channel))
        if (message.attachment != null) message.attachment!.blobId,
  };

  Set<String> ownBlobsSince(DateTime since) => {
    for (final posts in _posts.values)
      for (final post in posts)
        if (post.author == myId && post.attachment != null && post.at >= since.millisecondsSinceEpoch) post.attachment!.blobId,
  };

  List<String> holdersFor(String author) => [author, ..._neighbors.keys.where((user) => user != author)];

  List<(ServerChannel, ServerMessage)> files() {
    final result = <(ServerChannel, ServerMessage)>[];
    for (final channel in channels) {
      if (channel.kind != ChannelKind.text || !canRead(channel.id)) continue;
      for (final message in messages(channel.id)) {
        if (message.attachment != null) result.add((channel, message));
      }
    }
    result.sort((a, b) => b.$2.at.compareTo(a.$2.at));
    return result;
  }

  Stream<(String, Map<String, dynamic>)> get voiceSignals => _voiceSignals.stream;

  bool _fresh(VoicePresence presence) => _now().millisecondsSinceEpoch - (_heard[presence.key] ?? presence.at) < voiceExpiry.inMilliseconds;

  List<List<VoicePresence>> get voiceParticipants {
    final groups = <String, List<VoicePresence>>{};
    for (final presence in _voice.values) {
      if (presence.channel.isEmpty || !_fresh(presence) || _banned(presence.userId)) continue;
      (groups[presence.channel] ??= []).add(presence);
    }
    return groups.values.toList();
  }

  List<VoicePresence> voiceIn(String channel) {
    final list = [
      for (final presence in _voice.values)
        if (presence.channel == channel && _fresh(presence) && !_banned(presence.userId)) presence,
    ];
    list.sort((a, b) => a.at.compareTo(b.at));
    return list;
  }

  VoicePresence? voiceOf(String key) {
    final presence = _voice[key];
    return presence != null && presence.channel.isNotEmpty && _fresh(presence) ? presence : null;
  }

  Future<void> announceVoice({required String channel, bool micOff = false, bool deafened = false, bool camera = false, bool screen = false}) async {
    final draft = VoicePresence(
      userId: myId,
      deviceId: link.deviceId,
      channel: channel,
      at: _now().millisecondsSinceEpoch,
      micOff: micOff,
      deafened: deafened,
      camera: camera,
      screen: screen,
    );
    final signed = VoicePresence(
      userId: draft.userId,
      deviceId: draft.deviceId,
      channel: draft.channel,
      at: draft.at,
      micOff: micOff,
      deafened: deafened,
      camera: camera,
      screen: screen,
      signature: await signer(draft.signedText(serverId)),
    );
    _myVoice = channel.isEmpty ? null : signed;
    _voice[signed.key] = signed;
    _heard[signed.key] = signed.at;
    _changed();
    for (final user in _neighbors.keys) {
      unawaited(link.send(user, ServerFrames.voice, _voiceFrame(signed)));
    }
  }

  Map<String, dynamic> _voiceFrame(VoicePresence presence) => {
    's': serverId,
    'p': presence.toJson(),
    if (_proofs[presence.userId] case final proof?) 'r': {presence.userId: proof.toJson()},
  };

  Future<void> _onVoice(String sender, Map<String, dynamic> body) async {
    await _acceptProofs(body['r']);
    final presence = VoicePresence.fromJson(body['p']);
    if (presence == null || presence.userId == myId && presence.deviceId == link.deviceId || _banned(presence.userId)) return;
    if (presence.channel.isNotEmpty && _state?.channel(presence.channel)?.kind != ChannelKind.voice) return;
    final known = _voice[presence.key];
    if (known != null && known.at >= presence.at) return;
    final now = _now().millisecondsSinceEpoch;
    if ((presence.at - now).abs() > voiceClockSkew.inMilliseconds) return;
    final key = _proofs[presence.userId]?.publicKey;
    if (key == null || !await verify(key, presence.signedText(serverId), presence.signature)) return;
    _voice[presence.key] = presence;
    _heard[presence.key] = now;
    _changed();
    for (final user in _neighbors.keys) {
      if (user != sender && user != presence.userId) unawaited(link.send(user, ServerFrames.voice, _voiceFrame(presence)));
    }
  }

  Future<bool> sendVoiceSignal(String user, String device, Map<String, dynamic> body) async {
    final payload = {...body, 's': serverId, 'to': device, 'from': link.deviceId};
    if (link.linked(user)) return link.send(user, ServerFrames.voiceSignal, payload);
    link.reach([user]);
    try {
      await link.ready.firstWhere((ready) => ready == user).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      return false;
    } on StateError {
      return false;
    }
    return link.send(user, ServerFrames.voiceSignal, payload);
  }

  Future<bool> moderateVoice(String targetUserId, {String? targetChannel, String? deviceId}) async {
    if (!can(Permission.moveVoice) && roleOf(myId) != ServerRole.owner) return false;
    if (!outranks(targetUserId) && roleOf(myId) != ServerRole.owner) return false;
    final presence = _voice.values.where((p) => p.userId == targetUserId && (deviceId == null || p.deviceId == deviceId)).toList();
    if (presence.isEmpty) return false;
    var success = false;
    for (final p in presence) {
      final ok = await sendVoiceSignal(targetUserId, p.deviceId, {
        'k': 'voice_mod',
        'target': targetUserId,
        'action': targetChannel == null || targetChannel.isEmpty ? 'disconnect' : 'move',
        'channel': targetChannel ?? '',
      });
      if (ok) success = true;
    }
    return success;
  }

  static String activityConversation(String serverId, String channel) => 'srv:$serverId:$channel';

  bool canPlay(String channel, String userId) {
    final found = _state?.channel(channel);
    if (found == null || _banned(userId) || !_proofs.containsKey(userId) || !admits(found, userId)) return false;
    return found.kind != ChannelKind.voice || voiceIn(channel).any((presence) => presence.userId == userId);
  }

  ServerMessage? roomActivity(String channel) {
    if (_state?.channel(channel)?.kind != ChannelKind.voice) return null;
    final present = {for (final presence in voiceIn(channel)) presence.userId};
    return messages(channel).where((message) => message.activity != null && present.contains(message.author)).lastOrNull;
  }

  List<ServerMessage> roomActivities(String channel) {
    if (_state?.channel(channel)?.kind != ChannelKind.voice) return const [];
    final present = {for (final presence in voiceIn(channel)) presence.userId};
    return messages(channel).where((message) => message.activity != null && present.contains(message.author)).toList();
  }

  int prune({int keepPerChannel = 300, int? olderThanMs}) {
    var totalPruned = 0;
    final cutoff = olderThanMs != null ? _now().millisecondsSinceEpoch - olderThanMs : null;
    for (final channel in _posts.keys.toList()) {
      final posts = _posts[channel];
      if (channel == profileChannel) {
        if (posts == null) continue;
        final latest = <String>{for (final post in posts) _profileOf(post.author)?.id ?? ''};
        final kept = posts.where((post) => latest.contains(post.id)).toList();
        totalPruned += posts.length - kept.length;
        _posts[channel] = kept;
        continue;
      }
      if (posts == null || posts.length <= keepPerChannel) continue;
      final originalCount = posts.length;
      final filtered = posts.where((post) {
        if (cutoff != null && post.at < cutoff) return false;
        return true;
      }).toList();
      if (filtered.length > keepPerChannel) {
        _posts[channel] = filtered.sublist(filtered.length - keepPerChannel);
      } else {
        _posts[channel] = filtered;
      }
      totalPruned += (originalCount - _posts[channel]!.length);
    }
    if (totalPruned > 0) {
      _scheduleSave();
      _changed();
    }
    return totalPruned;
  }
}
