enum DownloadMode {
  never,
  byType,
  bySize,
  all;

  static DownloadMode fromString(String? value) {
    switch (value) {
      case 'byType':
        return DownloadMode.byType;
      case 'bySize':
        return DownloadMode.bySize;
      case 'all':
        return DownloadMode.all;
      default:
        return DownloadMode.never;
    }
  }

  String get value => name;
}

const List<String> mediaCategories = ['photo', 'audio', 'video', 'file'];

const List<int> downloadSizeLimitsMb = [5, 15, 50, 100];

bool shouldAutoDownload({
  required DownloadMode mode,
  required List<String> categories,
  required int limitMb,
  required String mediaType,
  required int sizeBytes,
}) {
  switch (mode) {
    case DownloadMode.never:
      return false;
    case DownloadMode.all:
      return true;
    case DownloadMode.bySize:
      return sizeBytes > 0 && sizeBytes <= limitMb * 1024 * 1024;
    case DownloadMode.byType:
      if (!categories.contains(mediaType)) return false;
      if (limitMb <= 0) return true;
      return sizeBytes > 0 && sizeBytes <= limitMb * 1024 * 1024;
  }
}
