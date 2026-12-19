import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

typedef _InitNative = Pointer<Void> Function();
typedef _CompressNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Int32,
  Int32,
  Int32,
  Int32,
  Pointer<Pointer<Uint8>>,
  Pointer<UnsignedLong>,
  Int32,
  Int32,
  Int32,
);
typedef _Compress = int Function(Pointer<Void>, Pointer<Uint8>, int, int, int, int, Pointer<Pointer<Uint8>>, Pointer<UnsignedLong>, int, int, int);
typedef _FreeNative = Void Function(Pointer<Uint8>);
typedef _Free = void Function(Pointer<Uint8>);
typedef _DestroyNative = Int32 Function(Pointer<Void>);
typedef _Destroy = int Function(Pointer<Void>);

class NativeJpeg {
  const NativeJpeg();

  static const _channel = MethodChannel('nullpeer/media');
  static bool _channelBroken = false;
  static bool? _turbo;

  static Future<Uint8List?> _turboApart(Uint8List rgba, int width, int height, int quality) =>
      Isolate.run(() => _TurboJpeg.open()?.encode(rgba, width, height, quality));

  static bool get _viaChannel => Platform.isAndroid || Platform.isWindows || Platform.isIOS || Platform.isMacOS;

  Future<Uint8List?> encode(Uint8List rgba, int width, int height, int quality) async {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) return null;
    if (_viaChannel) {
      if (_channelBroken) return null;
      try {
        return await _channel.invokeMethod<Uint8List>('encodeJpeg', {'rgba': rgba, 'width': width, 'height': height, 'quality': quality});
      } on MissingPluginException {
        _channelBroken = true;
        return null;
      } on PlatformException {
        return null;
      }
    }
    if (Platform.isLinux && (_turbo ??= _TurboJpeg.open() != null)) {
      try {
        return await _turboApart(rgba, width, height, quality);
      } on Object {
        return null;
      }
    }
    return null;
  }
}

class _TurboJpeg {
  _TurboJpeg(DynamicLibrary library)
    : init = library.lookupFunction<_InitNative, _InitNative>('tjInitCompress'),
      compress = library.lookupFunction<_CompressNative, _Compress>('tjCompress2'),
      free = library.lookupFunction<_FreeNative, _Free>('tjFree'),
      destroy = library.lookupFunction<_DestroyNative, _Destroy>('tjDestroy');

  final _InitNative init;
  final _Compress compress;
  final _Free free;
  final _Destroy destroy;

  static const _pixelRgba = 7;
  static const _subsample420 = 2;

  static _TurboJpeg? open() {
    for (final name in const ['libturbojpeg.so.0', 'libturbojpeg.so']) {
      try {
        return _TurboJpeg(DynamicLibrary.open(name));
      } on Object {
        continue;
      }
    }
    return null;
  }

  Uint8List? encode(Uint8List rgba, int width, int height, int quality) {
    final handle = init();
    if (handle == nullptr) return null;
    final source = malloc<Uint8>(rgba.length);
    final output = calloc<Pointer<Uint8>>();
    final size = calloc<UnsignedLong>();
    try {
      source.asTypedList(rgba.length).setAll(0, rgba);
      if (compress(handle, source, width, 0, height, _pixelRgba, output, size, _subsample420, quality, 0) != 0 || output.value == nullptr) return null;
      return Uint8List.fromList(output.value.asTypedList(size.value));
    } finally {
      if (output.value != nullptr) free(output.value);
      destroy(handle);
      malloc.free(source);
      calloc.free(output);
      calloc.free(size);
    }
  }
}
