import 'dart:isolate';

import 'package:cryptography/cryptography.dart';

Future<List<int>> argon2Derive({required List<int> password, required List<int> salt, required int memory, required int iterations, required int parallelism}) {
  return Isolate.run(() async {
    final algorithm = Argon2id(memory: memory, iterations: iterations, parallelism: parallelism, hashLength: 64);
    final key = await algorithm.deriveKey(secretKey: SecretKey(password), nonce: salt);
    return key.extractBytes();
  });
}
