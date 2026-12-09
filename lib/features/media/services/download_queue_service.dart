import 'dart:async';

import 'package:flutter/foundation.dart';

enum DownloadState { waiting, downloading, done, cancelled, failed }

class QueueItem {
  QueueItem({required this.id, required this.title, required this.type, required this.start, this.sizeBytes, this.onCancel, this.onStuck});

  final String id;
  final String title;
  final String type;
  final int? sizeBytes;
  final Future<void> Function() start;
  final void Function()? onCancel;
  final void Function()? onStuck;

  final ValueNotifier<double> progress = ValueNotifier<double>(0);
  DownloadState state = DownloadState.waiting;
  bool urgent = false;
  DateTime lastActivity = DateTime.now();
  final Completer<void> _done = Completer<void>();

  bool get active => state == DownloadState.waiting || state == DownloadState.downloading;
}

class DownloadQueue extends ChangeNotifier {
  DownloadQueue({int limit = defaultLimit, Duration? stuckTimeout})
    : _limit = limit.clamp(minLimit, maxLimit),
      _stuckTimeout = stuckTimeout ?? DownloadQueue.stuckTimeout;

  static final DownloadQueue instance = DownloadQueue();

  static const int defaultLimit = 2;
  static const int minLimit = 1;
  static const int maxLimit = 4;
  static const int smallFileThreshold = 16 * 1024 * 1024;
  static const int smallLaneLimit = 4;
  static const Duration stuckTimeout = Duration(seconds: 90);
  final Duration _stuckTimeout;

  int _limit;
  int get limit => _limit;

  set limit(int value) {
    _limit = value.clamp(minLimit, maxLimit);
    _advance();
    notifyListeners();
  }

  final List<QueueItem> _items = [];
  final Set<String> _urgent = {};
  Timer? _watchdog;
  bool _paused = false;
  final List<QueueItem> _pausedByClose = [];

  bool get paused => _paused;

  List<QueueItem> get items => List.unmodifiable(_items);

  QueueItem? byId(String id) {
    QueueItem? last;
    for (final item in _items) {
      if (item.id != id) continue;
      if (item.active) return item;
      last = item;
    }
    return last;
  }

  bool _isSmall(QueueItem item) => item.sizeBytes != null && item.sizeBytes! <= smallFileThreshold;

  int get _downloadingLarge => _items.where((i) => i.state == DownloadState.downloading && !_isSmall(i)).length;

  int get _downloadingSmall => _items.where((i) => i.state == DownloadState.downloading && _isSmall(i)).length;

  void promote(String id) {
    _urgent.add(id);
    final item = byId(id);
    if (item != null && item.state == DownloadState.waiting) {
      item.urgent = true;
      _urgent.remove(id);
      _advance();
      notifyListeners();
    }
  }

  Future<void> enqueue({
    required String id,
    required String title,
    required String type,
    required Future<void> Function() start,
    int? sizeBytes,
    void Function()? onCancel,
    void Function()? onStuck,
  }) {
    final existing = byId(id);
    if (existing != null && existing.active) return existing._done.future;

    final item = QueueItem(id: id, title: title, type: type, start: start, sizeBytes: sizeBytes, onCancel: onCancel, onStuck: onStuck);
    item.urgent = _urgent.remove(id);
    _items.add(item);
    _advance();
    notifyListeners();
    return item._done.future;
  }

  void finish(String id, {bool failed = false}) {
    final item = byId(id);
    if (item == null || !item.active) return;
    item.state = failed ? DownloadState.failed : DownloadState.done;
    _close(item);
  }

  void activity(String id, double progress) {
    final item = byId(id);
    if (item == null || !item.active) return;
    item.lastActivity = DateTime.now();
    if (progress != item.progress.value) item.progress.value = progress;
  }

  void cancel(String id) {
    final item = byId(id);
    if (item == null || !item.active) return;
    final wasDownloading = item.state == DownloadState.downloading;
    item.state = DownloadState.cancelled;
    if (wasDownloading) {
      try {
        item.onCancel?.call();
      } catch (_) {}
    }
    _close(item);
  }

  void pauseAll() {
    _paused = true;
    for (final item in _items.where((i) => i.state == DownloadState.downloading).toList()) {
      item.state = DownloadState.cancelled;
      _pausedByClose.add(item);
      _close(item);
    }
  }

  void resumeAll() {
    _paused = false;
    for (final item in _pausedByClose) {
      item.state = DownloadState.waiting;
      item.progress.value = 0;
      _items.add(item);
    }
    _pausedByClose.clear();
    _advance();
    notifyListeners();
  }

  void _close(QueueItem item) {
    if (!item._done.isCompleted) item._done.complete();
    _advance();
    notifyListeners();
  }

  void _advance() {
    if (_paused) return;
    _watchdog?.cancel();
    _watchdog = Timer(_stuckTimeout, _checkStuck);

    for (final item in _items) {
      if (item.state != DownloadState.waiting) continue;
      if (item.urgent) {
        _start(item);
        continue;
      }
      if (_isSmall(item)) {
        if (_downloadingSmall < smallLaneLimit) {
          _start(item);
        }
      } else {
        if (_downloadingLarge < _limit) {
          _start(item);
        }
      }
    }
  }

  void _start(QueueItem item) {
    item.state = DownloadState.downloading;
    item.lastActivity = DateTime.now();
    item
        .start()
        .then((_) {
          if (item.state == DownloadState.downloading) {
            item.state = DownloadState.done;
            _close(item);
          }
        })
        .catchError((Object _) {
          if (item.state == DownloadState.downloading) {
            item.state = DownloadState.failed;
            _close(item);
          }
        });
  }

  void _checkStuck() {
    final now = DateTime.now();
    for (final item in _items) {
      if (item.state != DownloadState.downloading) continue;
      if (now.difference(item.lastActivity) < _stuckTimeout) continue;
      item.state = DownloadState.cancelled;
      try {
        item.onStuck?.call();
      } catch (_) {}
      _close(item);
    }
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }
}
