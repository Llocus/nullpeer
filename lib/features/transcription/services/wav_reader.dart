import 'dart:typed_data';

const transcriptionSampleRate = 16000;

Float32List? wavToSamples(Uint8List wav) {
  if (wav.length < 44) return null;
  final data = ByteData.sublistView(wav);
  String tag(int offset) => String.fromCharCodes(wav.sublist(offset, offset + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  var offset = 12;
  int? format;
  int? channels;
  int? rate;
  int? bits;
  Uint8List? body;
  while (offset + 8 <= wav.length) {
    final id = tag(offset);
    final size = data.getUint32(offset + 4, Endian.little);
    final start = offset + 8;
    final end = start + size > wav.length ? wav.length : start + size;
    if (id == 'fmt ' && end - start >= 16) {
      format = data.getUint16(start, Endian.little);
      channels = data.getUint16(start + 2, Endian.little);
      rate = data.getUint32(start + 4, Endian.little);
      bits = data.getUint16(start + 14, Endian.little);
    } else if (id == 'data') {
      body = Uint8List.sublistView(wav, start, end);
      break;
    }
    offset = start + size + (size.isOdd ? 1 : 0);
  }
  if (body == null || format != 1 || bits != 16 || channels == null || channels < 1 || rate == null || rate <= 0) return null;
  final pcm = ByteData.sublistView(body);
  final frames = body.length ~/ (2 * channels);
  final mono = Float32List(frames);
  for (var frame = 0; frame < frames; frame++) {
    var sum = 0;
    for (var channel = 0; channel < channels; channel++) {
      sum += pcm.getInt16((frame * channels + channel) * 2, Endian.little);
    }
    mono[frame] = sum / channels / 32768;
  }
  if (rate == transcriptionSampleRate) return mono;
  final length = (frames * transcriptionSampleRate / rate).floor();
  final resampled = Float32List(length);
  for (var index = 0; index < length; index++) {
    final position = index * rate / transcriptionSampleRate;
    final left = position.floor();
    final right = left + 1 < frames ? left + 1 : left;
    final weight = position - left;
    resampled[index] = mono[left] * (1 - weight) + mono[right] * weight;
  }
  return resampled;
}
