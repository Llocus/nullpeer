enum TransferLevel {
  saver,
  balanced,
  max;

  static TransferLevel fromString(String? value) => values.firstWhere((level) => level.name == value, orElse: () => TransferLevel.max);
}

class TransferProfile {
  const TransferProfile({required this.highWater, required this.window, required this.prefetch, required this.prefetchLimit});

  final int highWater;
  final int window;
  final Set<String> prefetch;
  final int prefetchLimit;

  static const metered = TransferProfile(highWater: 1 << 20, window: 16, prefetch: {}, prefetchLimit: 0);
  static const saver = TransferProfile(highWater: 2 << 20, window: 32, prefetch: {'photo'}, prefetchLimit: 8 << 20);
  static const balanced = TransferProfile(highWater: 6 << 20, window: 64, prefetch: {'photo', 'audio'}, prefetchLimit: 25 << 20);
  static const max = TransferProfile(highWater: 16 << 20, window: 128, prefetch: {'photo', 'audio', 'video'}, prefetchLimit: 64 << 20);

  static TransferProfile of(TransferLevel level, {required bool metered}) {
    if (metered) return TransferProfile.metered;
    return switch (level) {
      TransferLevel.saver => saver,
      TransferLevel.balanced => balanced,
      TransferLevel.max => max,
    };
  }

  bool prefetches(String category, int size) => prefetch.contains(category) && size > 0 && size <= prefetchLimit;
}
