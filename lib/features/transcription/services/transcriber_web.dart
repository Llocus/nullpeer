import 'dart:typed_data';

bool get transcriberSupported => false;

Future<String> transcribeSamples({required String modelPath, required Float32List samples, required String language}) =>
    Future.error(UnsupportedError('transcription is not available here'));
