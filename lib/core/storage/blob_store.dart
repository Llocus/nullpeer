import 'dart:typed_data';

import 'blob_store_io.dart' if (dart.library.js_interop) 'blob_store_web.dart';

abstract interface class BlobSource {
  Future<Uint8List?> get(String id);
}

abstract interface class BlobStore implements BlobSource {
  Future<void> put(String id, Uint8List bytes, {bool durable = true});
  @override
  Future<Uint8List?> get(String id);
  Future<void> delete(String id);
}

BlobStore openBlobStore(String userId) => createBlobStore(userId);

class MemoryBlobStore implements BlobStore {
  final Map<String, Uint8List> _blobs = {};

  @override
  Future<void> put(String id, Uint8List bytes, {bool durable = true}) async => _blobs[id] = bytes;

  @override
  Future<Uint8List?> get(String id) async => _blobs[id];

  @override
  Future<void> delete(String id) async => _blobs.remove(id);
}
