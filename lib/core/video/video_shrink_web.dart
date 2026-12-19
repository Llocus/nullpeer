class VideoShrink {
  const VideoShrink();

  Future<String?> compress(String input, {void Function(double progress)? onProgress}) async => null;

  Future<Map<String, Object?>?> probe(String path, {required int side, required int limit}) async => null;
}
