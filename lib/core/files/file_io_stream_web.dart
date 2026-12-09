import 'dart:typed_data';

const bool supportsDiskStreaming = false;

Future<int> getDiskFileLength(String path) async => 0;

Future<Uint8List> readDiskFileSegment(String path, int offset, int length) async => Uint8List(0);

abstract interface class DiskFileWriter {
  Future<void> write(Uint8List bytes);
  Future<void> close();
  Future<void> abort();
}

class _WebDiskFileWriter implements DiskFileWriter {
  @override
  Future<void> write(Uint8List bytes) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> abort() async {}
}

Future<DiskFileWriter> openDiskFileWriter(String destinationPath) async => _WebDiskFileWriter();
