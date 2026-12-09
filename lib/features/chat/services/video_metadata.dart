import 'dart:convert';
import 'dart:typed_data';

class BytePatch {
  const BytePatch(this.offset, this.length, [this.bytes]);

  final int offset;
  final int length;
  final Uint8List? bytes;

  int get end => offset + length;

  void applyTo(Uint8List chunk, int chunkOffset) {
    final start = offset > chunkOffset ? offset : chunkOffset;
    final stop = end < chunkOffset + chunk.length ? end : chunkOffset + chunk.length;
    if (start >= stop) return;
    final source = bytes;
    if (source == null) {
      chunk.fillRange(start - chunkOffset, stop - chunkOffset, 0);
    } else {
      chunk.setRange(start - chunkOffset, stop - chunkOffset, source, start - offset);
    }
  }
}

class VideoMetadata {
  VideoMetadata._();

  static const _mimes = {'video/mp4', 'video/quicktime', 'video/3gpp', 'audio/mp4'};
  static const _containers = {'moov', 'trak', 'mdia'};
  static const _private = {'udta', 'meta', 'uuid'};
  static const _stamped = {'mvhd', 'tkhd', 'mdhd'};
  static const maxMovie = 64 << 20;
  static final _free = Uint8List.fromList(ascii.encode('free'));

  static bool handles(String mime) => _mimes.contains(mime);

  static Future<List<BytePatch>> scan(int length, Future<Uint8List> Function(int offset, int length) read) async {
    final patches = <BytePatch>[];
    var position = 0;
    while (position + 8 <= length) {
      final head = await read(position, position + 16 <= length ? 16 : 8);
      final box = _header(head, 0, length - position);
      if (box == null) break;
      final (size, headerLength, type) = box;
      if (_private.contains(type)) {
        _blank(patches, position, size, headerLength);
      } else if (type == 'moov' && size <= maxMovie) {
        final movie = await read(position, size);
        _walk(movie, headerLength, size, position, patches, 0);
      }
      position += size;
    }
    return patches;
  }

  static Uint8List scrub(Uint8List bytes, List<BytePatch> patches) {
    if (patches.isEmpty) return bytes;
    final copy = Uint8List.fromList(bytes);
    for (final patch in patches) {
      patch.applyTo(copy, 0);
    }
    return copy;
  }

  static void apply(Uint8List chunk, int chunkOffset, List<BytePatch> patches) {
    for (final patch in patches) {
      patch.applyTo(chunk, chunkOffset);
    }
  }

  static (int, int, String)? _header(Uint8List data, int position, int available) {
    if (available < 8 || data.length - position < 8) return null;
    final view = ByteData.sublistView(data);
    var size = view.getUint32(position);
    var headerLength = 8;
    final type = latin1.decode(Uint8List.sublistView(data, position + 4, position + 8));
    if (size == 1) {
      if (data.length - position < 16) return null;
      size = view.getUint64(position + 8);
      headerLength = 16;
    } else if (size == 0) {
      size = available;
    }
    if (size < headerLength || size > available) return null;
    return (size, headerLength, type);
  }

  static void _blank(List<BytePatch> patches, int position, int size, int headerLength) {
    patches
      ..add(BytePatch(position + 4, 4, _free))
      ..add(BytePatch(position + headerLength, size - headerLength));
  }

  static void _walk(Uint8List data, int start, int end, int base, List<BytePatch> patches, int depth) {
    var position = start;
    while (position + 8 <= end) {
      final box = _header(data, position, end - position);
      if (box == null) return;
      final (size, headerLength, type) = box;
      if (_private.contains(type)) {
        _blank(patches, base + position, size, headerLength);
      } else if (_stamped.contains(type) && size >= headerLength + 4) {
        final stamps = data[position + headerLength] == 1 ? 16 : 8;
        if (size >= headerLength + 4 + stamps) patches.add(BytePatch(base + position + headerLength + 4, stamps));
      } else if (_containers.contains(type) && depth < 4) {
        _walk(data, position + headerLength, position + size, base, patches, depth + 1);
      }
      position += size;
    }
  }
}
