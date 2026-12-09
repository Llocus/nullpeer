import 'dart:convert';

import 'package:synchronized/synchronized.dart';

import '../../../core/storage/json_store.dart';
import 'double_ratchet_service.dart';

class StoredRatchetSessions implements RatchetStorage {
  StoredRatchetSessions(this._store);

  final JsonStore _store;
  final _lock = Lock();
  Map<String, dynamic>? _records;

  static Map<String, dynamic> _copy(Map<String, dynamic> record) => jsonDecode(jsonEncode(record)) as Map<String, dynamic>;

  Future<Map<String, dynamic>> _all() async => _records ??= Map<String, dynamic>.of(await _store.load());

  @override
  Future<Map<String, dynamic>?> load(String peerKey) => _lock.synchronized(() async {
    final record = (await _all())[peerKey];
    return record is Map ? _copy(record.cast<String, dynamic>()) : null;
  });

  @override
  Future<void> save(String peerKey, Map<String, dynamic> record) => _lock.synchronized(() async {
    final records = await _all();
    records[peerKey] = _copy(record);
    await _store.save(records);
  });

  @override
  Future<void> delete(String peerKey) => _lock.synchronized(() async {
    final records = await _all();
    if (records.remove(peerKey) != null) await _store.save(records);
  });
}
