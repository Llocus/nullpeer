import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'blob_store.dart';

BlobStore createBlobStore(String userId) => _IndexedBlobStore(userId);

class _IndexedBlobStore implements BlobStore {
  _IndexedBlobStore(this._userId);

  final String _userId;
  Future<web.IDBDatabase>? _database;

  static const _name = 'nullpeer-blobs';
  static const _storeName = 'blobs';

  Future<T> _complete<T extends JSAny?>(web.IDBRequest request) {
    final completer = Completer<T>();
    request.onsuccess = ((web.Event _) => completer.complete(request.result as T)).toJS;
    request.onerror = ((web.Event _) => completer.completeError(StateError('indexeddb request failed'))).toJS;
    return completer.future;
  }

  Future<web.IDBDatabase> _open() => _database ??= () {
    final request = web.window.indexedDB.open(_name, 1);
    request.onupgradeneeded = ((web.Event _) {
      final database = request.result as web.IDBDatabase;
      if (!database.objectStoreNames.contains(_storeName)) database.createObjectStore(_storeName);
    }).toJS;
    return _complete<web.IDBDatabase>(request);
  }();

  Future<web.IDBObjectStore> _store(String mode) async => (await _open()).transaction(_storeName.toJS, mode).objectStore(_storeName);

  JSString _key(String id) => '$_userId/$id'.toJS;

  @override
  Future<void> put(String id, Uint8List bytes, {bool durable = true}) async {
    await _complete<JSAny?>((await _store('readwrite')).put(bytes.toJS, _key(id)));
  }

  @override
  Future<Uint8List?> get(String id) async {
    final value = await _complete<JSAny?>((await _store('readonly')).get(_key(id)));
    return value.isA<JSUint8Array>() ? (value! as JSUint8Array).toDart : null;
  }

  @override
  Future<void> delete(String id) async {
    await _complete<JSAny?>((await _store('readwrite')).delete(_key(id)));
  }
}
