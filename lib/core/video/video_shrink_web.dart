class VideoShrink {
  const VideoShrink();

  Future<String?> compress(String input, {void Function(double progress)? onProgress, Future<void>? cancel}) async => null;

  Future<Map<String, Object?>?> probe(String path, {required int side, required int limit}) async => null;
}
