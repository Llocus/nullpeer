import '../../../core/crypto/master_key.dart';

typedef Verifier = Future<bool> Function(String publicKey, String text, String signature);

Future<bool> verifySignature(String publicKey, String text, String signature) => MasterKey.verify(publicKey, text, signature);

typedef Signer = Future<String> Function(String text);
