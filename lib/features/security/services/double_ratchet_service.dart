import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:synchronized/synchronized.dart';

abstract class RatchetStorage {
  Future<Map<String, dynamic>?> load(String peerKey);
  Future<void> save(String peerKey, Map<String, dynamic> record);
  Future<void> delete(String peerKey);
}

class DoubleRatchetService {
  static const int maxSkip = 1000;
  static const int maxStoredSkipped = 2000;
  static const int maxSessionsPerPeer = 3;

  final RatchetStorage storage;
  final String myDeviceId;
  final SimpleKeyPair myIdentity;

  DoubleRatchetService({required this.storage, required this.myDeviceId, required this.myIdentity});

  static final _crypto = DartCryptography();
  static final _x25519 = _crypto.x25519();
  static final _aes = _crypto.aesGcm();
  static final _hmac = _crypto.hmac(Sha256());
  static final _rnd = Random.secure();
  final Map<String, Lock> _locks = {};

  static String peerKeyOf(String peerUserId, String peerDeviceId) => '$peerUserId|$peerDeviceId';

  Future<Map<String, dynamic>> encrypt({
    required String peerUserId,
    required String peerDeviceId,
    required SimplePublicKey peerIdentity,
    required List<int> plaintext,
  }) {
    final pk = peerKeyOf(peerUserId, peerDeviceId);
    return _lockFor(pk).synchronized(() async {
      final record = await storage.load(pk) ?? {'active': null, 'sessions': <String, dynamic>{}};
      final sessions = Map<String, dynamic>.from(record['sessions'] as Map);
      Map<String, dynamic>? s = record['active'] != null ? _asMap(sessions[record['active']]) : null;
      if (s != null && s['peer_ik'] != _e(peerIdentity.bytes)) {
        sessions.clear();
        s = null;
      }

      if (s == null) {
        s = await _initAlice(peerDeviceId, peerIdentity);
        sessions[s['id'] as String] = s;
        record['active'] = s['id'];
      }

      final (nextCk, mk) = await _kdfCk(_b(s['cks']));
      s['cks'] = _e(nextCk);
      final header = {'dh': s['dhs_pub'], 'pn': s['pn'], 'n': s['ns']};
      s['ns'] = (s['ns'] as int) + 1;

      final packet = <String, dynamic>{
        'v': 2,
        'sid': s['id'],
        'from_dev': myDeviceId,
        'to_dev': peerDeviceId,
        'h': header,
        if (s['role'] == 'alice' && s['acked'] != true) 'init': {'ek': s['ek_pub']},
      };
      final box = await _aes.encrypt(plaintext, secretKey: SecretKey(mk), nonce: _randomBytes(12), aad: _ad(packet));
      packet['ct'] = _e(box.cipherText);
      packet['nonce'] = _e(box.nonce);
      packet['mac'] = _e(box.mac.bytes);

      sessions[s['id'] as String] = s;
      record['sessions'] = sessions;
      await storage.save(pk, record);
      return packet;
    });
  }

  Future<List<int>?> decrypt({required String peerUserId, required SimplePublicKey peerIdentity, required Map<String, dynamic> packet}) {
    final peerDeviceId = packet['from_dev']?.toString() ?? '';
    final pk = peerKeyOf(peerUserId, peerDeviceId);
    return _lockFor(pk).synchronized(() async {
      if (packet['to_dev'] != myDeviceId) return null;
      final record = await storage.load(pk) ?? {'active': null, 'sessions': <String, dynamic>{}};
      final sessions = Map<String, dynamic>.from(record['sessions'] as Map);
      final sid = packet['sid']?.toString() ?? '';

      Map<String, dynamic>? s = _asMap(sessions[sid]);
      if (s != null && s['peer_ik'] != _e(peerIdentity.bytes)) return null;
      final bool isNew = s == null;
      if (s == null) {
        final init = packet['init'];
        if (init is! Map) return null;
        s = await _initBob(sid, peerDeviceId, peerIdentity, init['ek'].toString());
        if (s == null) return null;
      }

      final work = jsonDecode(jsonEncode(s)) as Map<String, dynamic>;
      final plaintext = await _ratchetDecrypt(work, packet);
      if (plaintext == null) return null;

      if (work['role'] == 'alice') work['acked'] = true;
      sessions[sid] = work;

      final current = record['active']?.toString();
      if (current == null || current == sid || !sessions.containsKey(current)) {
        record['active'] = sid;
      } else {
        final a = _asMap(sessions[current])!;
        record['active'] = (work['initiator'].toString().compareTo(a['initiator'].toString()) < 0) ? sid : current;
      }
      if (isNew) _pruneSessions(sessions, record['active'].toString());
      record['sessions'] = sessions;
      await storage.save(pk, record);
      return plaintext;
    });
  }

  Future<bool> lostSession({required String peerUserId, required Map<String, dynamic> packet}) async {
    if (packet['v'] != 2 || packet['init'] != null || packet['to_dev'] != myDeviceId) return false;
    final peerDeviceId = packet['from_dev']?.toString() ?? '';
    final sid = packet['sid']?.toString() ?? '';
    if (peerDeviceId.isEmpty || sid.isEmpty) return false;
    final record = await storage.load(peerKeyOf(peerUserId, peerDeviceId));
    final sessions = record?['sessions'];
    return sessions is! Map || !sessions.containsKey(sid);
  }

  Future<void> reset(String peerUserId, String peerDeviceId) => storage.delete(peerKeyOf(peerUserId, peerDeviceId));

  Future<Map<String, dynamic>> _initAlice(String peerDeviceId, SimplePublicKey peerIdentity) async {
    final ek = await _x25519.newKeyPair();
    final ekPub = await ek.extractPublicKey();
    final sk = await _x3dh(
      dh1: await _dh(myIdentity, peerIdentity),
      dh2: await _dh(ek, peerIdentity),
      initiatorDevice: myDeviceId,
      responderDevice: peerDeviceId,
    );

    final dhs = await _x25519.newKeyPair();
    final (rk, cks) = await _kdfRk(sk, await _dh(dhs, peerIdentity));
    return {
      'id': _e(ekPub.bytes),
      'role': 'alice',
      'initiator': myDeviceId,
      'ek_pub': _e(ekPub.bytes),
      'rk': _e(rk),
      'cks': _e(cks),
      'ckr': null,
      'dhs_priv': _e(await dhs.extractPrivateKeyBytes()),
      'dhs_pub': _e((await dhs.extractPublicKey()).bytes),
      'dhr': _e(peerIdentity.bytes),
      'ns': 0,
      'nr': 0,
      'pn': 0,
      'skipped': <String, dynamic>{},
      'acked': false,
      'peer_ik': _e(peerIdentity.bytes),
    };
  }

  Future<Map<String, dynamic>?> _initBob(String sid, String peerDeviceId, SimplePublicKey peerIdentity, String ekB64) async {
    if (sid != ekB64) return null;
    final ekPub = SimplePublicKey(_b(ekB64), type: KeyPairType.x25519);
    final sk = await _x3dh(
      dh1: await _dh(myIdentity, peerIdentity),
      dh2: await _dh(myIdentity, ekPub),
      initiatorDevice: peerDeviceId,
      responderDevice: myDeviceId,
    );
    return {
      'id': sid,
      'role': 'bob',
      'initiator': peerDeviceId,
      'rk': _e(sk),
      'cks': null,
      'ckr': null,
      'dhs_priv': _e(await myIdentity.extractPrivateKeyBytes()),
      'dhs_pub': _e((await myIdentity.extractPublicKey()).bytes),
      'dhr': null,
      'ns': 0,
      'nr': 0,
      'pn': 0,
      'skipped': <String, dynamic>{},
      'peer_ik': _e(peerIdentity.bytes),
    };
  }

  Future<List<int>?> _ratchetDecrypt(Map<String, dynamic> s, Map<String, dynamic> packet) async {
    final h = _asMap(packet['h']);
    if (h == null) return null;
    final dh = h['dh']?.toString() ?? '';
    final n = h['n'] is int ? h['n'] as int : -1;
    final pn = h['pn'] is int ? h['pn'] as int : -1;
    if (n < 0 || pn < 0 || dh.isEmpty) return null;

    final skipped = Map<String, dynamic>.from(s['skipped'] as Map);
    final skKey = '$dh|$n';
    if (skipped.containsKey(skKey)) {
      final mk = _b(skipped.remove(skKey));
      s['skipped'] = skipped;
      return _open(mk, packet);
    }

    if (dh != s['dhr']) {
      if (!await _skip(s, skipped, pn)) return null;
      s['pn'] = s['ns'];
      s['ns'] = 0;
      s['nr'] = 0;
      s['dhr'] = dh;
      final dhr = SimplePublicKey(_b(dh), type: KeyPairType.x25519);
      final (rk1, ckr) = await _kdfRk(_b(s['rk']), await _dh(_kp(s), dhr));
      final newDhs = await _x25519.newKeyPair();
      s['dhs_priv'] = _e(await newDhs.extractPrivateKeyBytes());
      s['dhs_pub'] = _e((await newDhs.extractPublicKey()).bytes);
      final (rk2, cks) = await _kdfRk(rk1, await _dh(newDhs, dhr));
      s['rk'] = _e(rk2);
      s['ckr'] = _e(ckr);
      s['cks'] = _e(cks);
    }

    if (!await _skip(s, skipped, n)) return null;
    final (nextCk, mk) = await _kdfCk(_b(s['ckr']));
    s['ckr'] = _e(nextCk);
    s['nr'] = (s['nr'] as int) + 1;
    s['skipped'] = skipped;
    return _open(mk, packet);
  }

  Future<bool> _skip(Map<String, dynamic> s, Map<String, dynamic> skipped, int until) async {
    if (s['ckr'] == null) return true;
    if ((s['nr'] as int) + maxSkip < until) return false;
    while ((s['nr'] as int) < until) {
      final (nextCk, mk) = await _kdfCk(_b(s['ckr']));
      skipped['${s['dhr']}|${s['nr']}'] = _e(mk);
      s['ckr'] = _e(nextCk);
      s['nr'] = (s['nr'] as int) + 1;
    }
    while (skipped.length > maxStoredSkipped) {
      skipped.remove(skipped.keys.first);
    }
    return true;
  }

  Future<List<int>?> _open(List<int> mk, Map<String, dynamic> packet) async {
    try {
      return await _aes.decrypt(
        SecretBox(_b(packet['ct']), nonce: _b(packet['nonce']), mac: Mac(_b(packet['mac']))),
        secretKey: SecretKey(mk),
        aad: _ad(packet),
      );
    } catch (_) {
      return null;
    }
  }

  void _pruneSessions(Map<String, dynamic> sessions, String activeId) {
    while (sessions.length > maxSessionsPerPeer) {
      final victim = sessions.keys.firstWhere((k) => k != activeId);
      sessions.remove(victim);
    }
  }

  Future<List<int>> _x3dh({required List<int> dh1, required List<int> dh2, required String initiatorDevice, required String responderDevice}) async {
    final hkdf = _crypto.hkdf(hmac: _hmac, outputLength: 32);
    final key = await hkdf.deriveKey(
      secretKey: SecretKey([...dh1, ...dh2]),
      nonce: List.filled(32, 0),
      info: utf8.encode('nullpeer-x3dh-v1|$initiatorDevice|$responderDevice'),
    );
    return key.extractBytes();
  }

  Future<(List<int>, List<int>)> _kdfRk(List<int> rk, List<int> dhOut) async {
    final hkdf = _crypto.hkdf(hmac: _hmac, outputLength: 64);
    final out = await (await hkdf.deriveKey(secretKey: SecretKey(rk), nonce: rk, info: utf8.encode('nullpeer-ratchet-rk-v1'))).extractBytes();
    return (out.sublist(0, 32), out.sublist(32, 64));
  }

  Future<(List<int>, List<int>)> _kdfCk(List<int> ck) async {
    final next = await _hmac.calculateMac([0x02], secretKey: SecretKey(ck));
    final mk = await _hmac.calculateMac([0x01], secretKey: SecretKey(ck));
    return (next.bytes, mk.bytes);
  }

  Future<List<int>> _dh(KeyPair kp, SimplePublicKey pub) async => (await _x25519.sharedSecretKey(keyPair: kp, remotePublicKey: pub)).extractBytes();

  SimpleKeyPair _kp(Map<String, dynamic> s) => SimpleKeyPairData(
    _b(s['dhs_priv']),
    publicKey: SimplePublicKey(_b(s['dhs_pub']), type: KeyPairType.x25519),
    type: KeyPairType.x25519,
  );

  List<int> _ad(Map<String, dynamic> p) => utf8.encode(
    'nullpeer-dr-v1|${p['sid']}|${p['from_dev']}|${p['to_dev']}|'
    '${jsonEncode(p['h'])}|${p['init'] == null ? '' : jsonEncode(p['init'])}',
  );

  Lock _lockFor(String key) => _locks.putIfAbsent(key, () => Lock());

  static List<int> _randomBytes(int n) => List<int>.generate(n, (_) => _rnd.nextInt(256));
  static String _e(List<int> b) => base64Encode(b);
  static Uint8List _b(Object? s) => base64Decode(s.toString());
  static Map<String, dynamic>? _asMap(Object? o) => o is Map ? Map<String, dynamic>.from(o) : null;
}
