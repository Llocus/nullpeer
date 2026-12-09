import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _RlimitC = Int32 Function(Int32, Pointer<Uint64>);
typedef _RlimitDart = int Function(int, Pointer<Uint64>);

const int _rlimitNofile = 7;
const int _safeCeiling = 1048576;

int raiseFileDescriptorLimit() {
  if (!Platform.isLinux) return -1;
  final libc = DynamicLibrary.process();
  final getrlimit = libc.lookupFunction<_RlimitC, _RlimitDart>('getrlimit');
  final setrlimit = libc.lookupFunction<_RlimitC, _RlimitDart>('setrlimit');
  final r = calloc<Uint64>(2);
  try {
    if (getrlimit(_rlimitNofile, r) != 0) return -1;
    final soft = r[0];
    var hard = r[1];
    if (hard > _safeCeiling) hard = _safeCeiling;
    if (soft < hard) {
      r[0] = hard;
      if (setrlimit(_rlimitNofile, r) == 0) return hard;
      return soft;
    }
    return soft;
  } finally {
    calloc.free(r);
  }
}

int currentFileDescriptorLimit() {
  if (!Platform.isLinux) return -1;
  final libc = DynamicLibrary.process();
  final getrlimit = libc.lookupFunction<_RlimitC, _RlimitDart>('getrlimit');
  final r = calloc<Uint64>(2);
  try {
    return getrlimit(_rlimitNofile, r) == 0 ? r[0] : -1;
  } finally {
    calloc.free(r);
  }
}
