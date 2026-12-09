import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

web.Worker? _worker;
int _nextRequest = 0;
final Map<int, Completer<List<int>>> _pending = {};

web.Worker _ensureWorker() {
  final existing = _worker;
  if (existing != null) return existing;
  final worker = web.Worker('argon2_worker.js'.toJS);
  worker.onmessage = ((web.MessageEvent event) {
    final data = event.data as JSObject;
    final id = (data['id'] as JSNumber).toDartInt;
    final completer = _pending.remove(id);
    if (completer == null) return;
    if ((data['success'] as JSBoolean).toDart) {
      final hash = (data['hash'] as JSArray<JSNumber>).toDart.map((value) => value.toDartInt).toList();
      completer.complete(hash);
    } else {
      completer.completeError(StateError((data['error'] as JSString).toDart));
    }
  }).toJS;
  _worker = worker;
  return worker;
}

Future<List<int>> argon2Derive({required List<int> password, required List<int> salt, required int memory, required int iterations, required int parallelism}) {
  final worker = _ensureWorker();
  final id = ++_nextRequest;
  final completer = Completer<List<int>>();
  _pending[id] = completer;
  final message = JSObject()
    ..['id'] = id.toJS
    ..['password'] = password.map((value) => value.toJS).toList().toJS
    ..['salt'] = salt.map((value) => value.toJS).toList().toJS
    ..['memorySize'] = memory.toJS
    ..['iterations'] = iterations.toJS
    ..['parallelism'] = parallelism.toJS
    ..['hashLength'] = 64.toJS;
  worker.postMessage(message);
  return completer.future;
}
