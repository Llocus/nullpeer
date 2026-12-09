import 'dart:async';

class RateLimiter {
  RateLimiter(this.bytesPerSecond, {DateTime Function()? clock, Future<void> Function(Duration)? waiter, this.minWait = const Duration(milliseconds: 4)})
    : clock = clock ?? DateTime.now,
      waiter = waiter ?? Future<void>.delayed;

  final int bytesPerSecond;
  final DateTime Function() clock;
  final Future<void> Function(Duration) waiter;
  final Duration minWait;

  DateTime? _freeAt;

  Future<void> consume(int bytes) async {
    if (bytesPerSecond <= 0) return;
    final now = clock();
    var free = _freeAt;
    if (free == null || free.isBefore(now)) {
      free = now;
    }
    _freeAt = free.add(Duration(microseconds: (bytes * 1000000) ~/ bytesPerSecond));
    final wait = free.difference(now);
    if (wait >= minWait) {
      await waiter(wait);
    }
  }
}
