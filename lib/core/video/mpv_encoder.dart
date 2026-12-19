import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _CreateNative = Pointer<Void> Function();
typedef _SetOptionNative = Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _SetOption = int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _InitializeNative = Int32 Function(Pointer<Void>);
typedef _Initialize = int Function(Pointer<Void>);
typedef _CommandNative = Int32 Function(Pointer<Void>, Pointer<Pointer<Utf8>>);
typedef _Command = int Function(Pointer<Void>, Pointer<Pointer<Utf8>>);
typedef _WaitNative = Pointer<_Event> Function(Pointer<Void>, Double);
typedef _Wait = Pointer<_Event> Function(Pointer<Void>, double);
typedef _GetPropertyNative = Int32 Function(Pointer<Void>, Pointer<Utf8>, Int32, Pointer<Void>);
typedef _GetProperty = int Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Void>);
typedef _DestroyNative = Void Function(Pointer<Void>);
typedef _Destroy = void Function(Pointer<Void>);

final class _Event extends Struct {
  @Int32()
  external int id;
  @Int32()
  external int error;
  @Uint64()
  external int reply;
  external Pointer<Void> data;
}

final class _EndFile extends Struct {
  @Int32()
  external int reason;
  @Int32()
  external int error;
}

class _Mpv {
  _Mpv(DynamicLibrary library)
    : create = library.lookupFunction<_CreateNative, _CreateNative>('mpv_create'),
      setOption = library.lookupFunction<_SetOptionNative, _SetOption>('mpv_set_option_string'),
      initialize = library.lookupFunction<_InitializeNative, _Initialize>('mpv_initialize'),
      command = library.lookupFunction<_CommandNative, _Command>('mpv_command'),
      wait = library.lookupFunction<_WaitNative, _Wait>('mpv_wait_event'),
      getProperty = library.lookupFunction<_GetPropertyNative, _GetProperty>('mpv_get_property'),
      destroy = library.lookupFunction<_DestroyNative, _Destroy>('mpv_terminate_destroy');

  final _CreateNative create;
  final _SetOption setOption;
  final _Initialize initialize;
  final _Command command;
  final _Wait wait;
  final _GetProperty getProperty;
  final _Destroy destroy;

  static _Mpv? open() {
    for (final name in Platform.isWindows ? const ['libmpv-2.dll', 'mpv-2.dll'] : const ['libmpv.so.2', 'libmpv.so', 'libmpv.so.1']) {
      try {
        return _Mpv(DynamicLibrary.open(name));
      } on Object {
        continue;
      }
    }
    return null;
  }
}

const _eventShutdown = 1;
const _eventEndFile = 7;
const _eventFileLoaded = 8;
const _eventVideoReconfig = 17;
const _endEof = 0;
const _formatDouble = 5;
const _formatInt64 = 4;

class MpvVideoInfo {
  const MpvVideoInfo({required this.durationMs, required this.width, required this.height, this.jpeg});

  final int durationMs;
  final int width;
  final int height;
  final Uint8List? jpeg;
}

class MpvEncoder {
  const MpvEncoder();

  static bool? _available;

  static bool get available => _available ??= _Mpv.open() != null;

  static const encoders = ['h264_nvenc', 'h264_amf', 'h264_qsv', 'libx264', 'libopenh264'];

  static final Set<String> _broken = {};
  static String? _working;

  static List<String> get _order => [?_working, ...encoders.where((encoder) => encoder != _working && !_broken.contains(encoder))];

  Future<bool> compress(
    String input,
    String output, {
    required int shortSide,
    required int bitrate,
    required int audioBitrate,
    void Function(double progress)? onProgress,
    Future<void>? cancel,
  }) async {
    if (!available) return false;
    final flag = calloc<Uint8>();
    final address = flag.address;
    var released = false;
    unawaited(
      cancel?.then((_) {
        if (!released) flag.value = 1;
      }),
    );
    final port = ReceivePort();
    final listener = port.listen((message) {
      if (message is double) onProgress?.call(message);
    });
    final send = port.sendPort;
    try {
      for (final encoder in _order) {
        final done = await _encodeApart(input, output, shortSide, bitrate, audioBitrate, encoder, send, address);
        if (done) {
          _working = encoder;
          return true;
        }
        final file = File(output);
        if (await file.exists()) await file.delete();
        if (flag.value != 0) return false;
        if (encoder == _working) _working = null;
        _broken.add(encoder);
      }
      return false;
    } finally {
      released = true;
      calloc.free(flag);
      await listener.cancel();
      port.close();
    }
  }

  static Future<bool> _encodeApart(String input, String output, int shortSide, int bitrate, int audioBitrate, String encoder, SendPort send, int address) =>
      Isolate.run(() => _encode(input, output, shortSide, bitrate, audioBitrate, encoder, send, address));

  static Future<MpvVideoInfo?> _probeApart(String path, int side, int limit, String scratch) => Isolate.run(() => _probe(path, side, limit, scratch));

  Future<MpvVideoInfo?> probe(String path, {required int side, required int limit, required String scratch}) async {
    if (!available) return null;
    return _probeApart(path, side, limit, scratch);
  }
}

String _scale(int side) => "lavfi=[scale='if(gt(iw,ih),-2,min($side,iw))':'if(gt(iw,ih),min($side,ih),-2)',format=yuv420p]";

bool _encode(String input, String output, int side, int bitrate, int audioBitrate, String encoder, SendPort progress, int cancel) {
  final mpv = _Mpv.open();
  if (mpv == null) return false;
  return _run(
    mpv,
    input,
    {
      'o': output,
      'of': 'mp4',
      'ovc': encoder,
      'ovcopts': switch (encoder) {
        'libx264' => 'b=$bitrate,preset=veryfast,maxrate=${bitrate * 5 ~/ 4},bufsize=${bitrate * 2}',
        'libopenh264' => 'b=$bitrate',
        _ => 'b=$bitrate,maxrate=${bitrate * 5 ~/ 4},bufsize=${bitrate * 2}',
      },
      'oac': 'aac',
      'oacopts': 'b=$audioBitrate',
      'ofopts': 'movflags=+faststart',
      'ocopy-metadata': 'no',
      'vf': _scale(side),
      'sid': 'no',
    },
    (handle) {
      final value = _double(mpv, handle, 'percent-pos');
      if (value != null) progress.send((value / 100).clamp(0.0, 1.0));
    },
    stop: () => Pointer<Uint8>.fromAddress(cancel).value != 0,
  );
}

MpvVideoInfo? _probe(String path, int side, int limit, String scratch) {
  final mpv = _Mpv.open();
  if (mpv == null) return null;
  var duration = 0.0;
  var width = 0;
  var height = 0;
  Uint8List? jpeg;
  for (final quality in const [80, 65, 50, 35]) {
    final folder = Directory(scratch)..createSync(recursive: true);
    for (final old in folder.listSync()) {
      old.deleteSync();
    }
    var loaded = false;
    _run(
      mpv,
      path,
      {
        'vo': 'image',
        'vo-image-format': 'jpg',
        'vo-image-jpeg-quality': '$quality',
        'vo-image-outdir': scratch,
        'frames': '1',
        'start': '10%',
        'aid': 'no',
        'sid': 'no',
        'vf': "lavfi=[scale='if(gt(iw,ih),min($side,iw),-2)':'if(gt(iw,ih),-2,min($side,ih))']",
      },
      (_) {},
      loaded: (handle) {
        loaded = true;
        final length = _double(mpv, handle, 'duration') ?? 0;
        if (length > 0) duration = length;
        final w = _int(mpv, handle, 'video-dec-params/w') ?? 0;
        final h = _int(mpv, handle, 'video-dec-params/h') ?? 0;
        if (w == 0 || h == 0) return;
        final rotate = _int(mpv, handle, 'video-dec-params/rotate') ?? 0;
        (width, height) = rotate % 180 == 90 ? (h, w) : (w, h);
      },
    );
    if (!loaded) return null;
    final images = folder.listSync().whereType<File>().toList();
    final bytes = images.isEmpty ? null : images.first.readAsBytesSync();
    folder.deleteSync(recursive: true);
    if (bytes == null) break;
    if (bytes.length <= limit) {
      jpeg = bytes;
      break;
    }
  }
  return MpvVideoInfo(durationMs: (duration * 1000).round(), width: width, height: height, jpeg: jpeg);
}

bool _run(
  _Mpv mpv,
  String input,
  Map<String, String> options,
  void Function(Pointer<Void> handle) tick, {
  void Function(Pointer<Void> handle)? loaded,
  bool Function()? stop,
}) {
  final handle = mpv.create();
  if (handle == nullptr) return false;
  var ok = false;
  try {
    final base = {
      'config': 'no',
      'terminal': 'no',
      'idle': 'no',
      'load-scripts': 'no',
      'ytdl': 'no',
      'osc': 'no',
      'input-default-bindings': 'no',
      'audio-display': 'no',
      ...options,
    };
    for (final entry in base.entries) {
      _set(mpv, handle, entry.key, entry.value);
    }
    if (mpv.initialize(handle) < 0) return false;
    if (!_command(mpv, handle, ['loadfile', input])) return false;
    while (stop == null || !stop()) {
      final event = mpv.wait(handle, 0.25);
      final id = event.ref.id;
      if (id == 0) {
        tick(handle);
        continue;
      }
      if (id == _eventFileLoaded || id == _eventVideoReconfig) {
        loaded?.call(handle);
        continue;
      }
      if (id == _eventEndFile) {
        final data = event.ref.data.cast<_EndFile>();
        ok = data != nullptr && data.ref.reason == _endEof;
        break;
      }
      if (id == _eventShutdown) break;
    }
  } finally {
    mpv.destroy(handle);
  }
  return ok;
}

void _set(_Mpv mpv, Pointer<Void> handle, String name, String value) {
  using((arena) => mpv.setOption(handle, name.toNativeUtf8(allocator: arena), value.toNativeUtf8(allocator: arena)));
}

bool _command(_Mpv mpv, Pointer<Void> handle, List<String> args) {
  return using((arena) {
    final list = arena<Pointer<Utf8>>(args.length + 1);
    for (var index = 0; index < args.length; index++) {
      list[index] = args[index].toNativeUtf8(allocator: arena);
    }
    list[args.length] = nullptr;
    return mpv.command(handle, list) >= 0;
  });
}

double? _double(_Mpv mpv, Pointer<Void> handle, String name) {
  return using((arena) {
    final value = arena<Double>();
    return mpv.getProperty(handle, name.toNativeUtf8(allocator: arena), _formatDouble, value.cast()) >= 0 ? value.value : null;
  });
}

int? _int(_Mpv mpv, Pointer<Void> handle, String name) {
  return using((arena) {
    final value = arena<Int64>();
    return mpv.getProperty(handle, name.toNativeUtf8(allocator: arena), _formatInt64, value.cast()) >= 0 ? value.value : null;
  });
}
