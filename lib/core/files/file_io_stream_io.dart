import 'dart:io';
import 'dart:typed_data';

const bool supportsDiskStreaming = true;

Future<int> getDiskFileLength(String path) async {
  final file = File(path);
  return file.length();
}

Future<Uint8List> readDiskFileSegment(String path, int offset, int length) async {
  final file = File(path);
  final raf = await file.open(mode: FileMode.read);
  try {
    await raf.setPosition(offset);
    return await raf.read(length);
  } finally {
    await raf.close();
  }
}

abstract interface class DiskFileWriter {
  Future<void> write(Uint8List bytes);
  Future<void> close();
  Future<void> abort();
}

class _IoDiskFileWriter implements DiskFileWriter {
  _IoDiskFileWriter(this._path, this._raf);
  final String _path;
  final RandomAccessFile _raf;

  @override
  Future<void> write(Uint8List bytes) => _raf.writeFrom(bytes);

  @override
  Future<void> close() async {
    await _raf.flush();
    await _raf.close();
  }

  @override
  Future<void> abort() async {
    try {
      await _raf.close();
    } finally {
      final file = File(_path);
      if (await file.exists()) await file.delete();
    }
  }
}

Future<DiskFileWriter> openDiskFileWriter(String destinationPath) async {
  final file = File(destinationPath);
  final raf = await file.open(mode: FileMode.write);
  return _IoDiskFileWriter(destinationPath, raf);
}
