import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

typedef _AllocNative = Pointer<Void> Function(Int32);
typedef _Alloc = Pointer<Void> Function(int);
typedef _ReleaseNative = Void Function(Pointer<Void>);
typedef _Release = void Function(Pointer<Void>);
typedef _LoadNative = Pointer<Void> Function(Pointer<Uint8>);
typedef _Load = Pointer<Void> Function(Pointer<Uint8>);
typedef _TranscribeNative = Pointer<Uint8> Function(Pointer<Void>, Pointer<Float>, Int32, Pointer<Uint8>, Int32);
typedef _Transcribe = Pointer<Uint8> Function(Pointer<Void>, Pointer<Float>, int, Pointer<Uint8>, int);

const _libraryName = 'libnullpeer_transcriber.so';

bool get transcriberSupported => Platform.isAndroid || Platform.isLinux;

DynamicLibrary _open() {
  if (Platform.isLinux) {
    final bundled = File('${File(Platform.resolvedExecutable).parent.path}/lib/$_libraryName');
    if (bundled.existsSync()) return DynamicLibrary.open(bundled.path);
  }
  return DynamicLibrary.open(_libraryName);
}

String _run(String modelPath, Float32List samples, String language, int threads) {
  final library = _open();
  final alloc = library.lookupFunction<_AllocNative, _Alloc>('at_alloc');
  final release = library.lookupFunction<_ReleaseNative, _Release>('at_release');
  final load = library.lookupFunction<_LoadNative, _Load>('at_load');
  final unload = library.lookupFunction<_ReleaseNative, _Release>('at_unload');
  final transcribe = library.lookupFunction<_TranscribeNative, _Transcribe>('at_transcribe');

  Pointer<Uint8> text(String value) {
    final bytes = utf8.encode(value);
    final pointer = alloc(bytes.length + 1).cast<Uint8>();
    if (pointer == nullptr) throw StateError('out of memory');
    pointer.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    return pointer;
  }

  final path = text(modelPath);
  final code = text(language);
  final buffer = alloc(max(samples.length, 1) * 4).cast<Float>();
  if (buffer == nullptr) throw StateError('out of memory');
  buffer.asTypedList(samples.length).setAll(0, samples);
  final context = load(path);
  try {
    if (context == nullptr) throw StateError('the transcription model could not be opened');
    final output = transcribe(context, buffer, samples.length, code, threads);
    if (output == nullptr) throw StateError('the audio could not be transcribed');
    var length = 0;
    while (output[length] != 0) {
      length++;
    }
    final result = utf8.decode(output.asTypedList(length), allowMalformed: true);
    release(output.cast());
    return result.trim();
  } finally {
    if (context != nullptr) unload(context);
    release(buffer.cast());
    release(path.cast());
    release(code.cast());
  }
}

Future<String> transcribeSamples({required String modelPath, required Float32List samples, required String language}) {
  final threads = max(1, min(Platform.numberOfProcessors - 1, 6));
  return Isolate.run(() => _run(modelPath, samples, language, threads));
}
