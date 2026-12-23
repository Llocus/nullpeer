import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'blob_store.dart';

BlobStore createBlobStore(String userId) => _FileBlobStore(userId);

class _FileBlobStore implements BlobStore {
  _FileBlobStore(this._userId);

  final String _userId;
  Directory? _directory;

  static final _safeId = RegExp(r'^[0-9a-f]{32}$');

  Future<File> _file(String id) async {
    if (!_safeId.hasMatch(id) || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(_userId)) throw ArgumentError('invalid blob id');
    final directory = _directory ??= await Directory(p.join((await getApplicationSupportDirectory()).path, 'blobs', _userId)).create(recursive: true);
    return File(p.join(directory.path, id));
  }

  @override
  Future<void> put(String id, Uint8List bytes, {bool durable = true}) async {
    final file = await _file(id);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: durable);
    await temporary.rename(file.path);
  }

  @override
  Future<Uint8List?> get(String id) async {
    final file = await _file(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> delete(String id) async {
    final file = await _file(id);
    if (await file.exists()) await file.delete();
  }
}
