class NetworkClock {
  NetworkClock._();

  static const ignoreBelow = Duration(seconds: 2);
  static const maxRoundTrip = Duration(seconds: 2);
  static const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};

  static Duration _offset = Duration.zero;

  static Duration get offset => _offset;

  static DateTime now() => DateTime.now().add(_offset);

  static DateTime ofLocal(DateTime local) => local.add(_offset);

  static void reset() => _offset = Duration.zero;

  static void observe(String? date, {required DateTime sent, required DateTime received}) {
    final server = parseHttpDate(date);
    if (server == null || received.isBefore(sent) || received.difference(sent) > maxRoundTrip) return;
    final middle = sent.add(received.difference(sent) ~/ 2);
    final measured = server.add(const Duration(milliseconds: 500)).difference(middle);
    if (measured.abs() < ignoreBelow) {
      _offset = Duration.zero;
    } else if ((measured - _offset).abs() >= const Duration(seconds: 1)) {
      _offset = measured;
    }
  }

  static DateTime? parseHttpDate(String? value) {
    if (value == null) return null;
    final parts = value.trim().split(RegExp(r'\s+'));
    if (parts.length != 6 || parts[5].toUpperCase() != 'GMT') return null;
    final day = int.tryParse(parts[1]);
    final month = _months[parts[2].toLowerCase()];
    final year = int.tryParse(parts[3]);
    final time = parts[4].split(':').map(int.tryParse).toList();
    if (day == null || month == null || year == null || time.length != 3 || time.any((part) => part == null)) return null;
    return DateTime.utc(year, month, day, time[0]!, time[1]!, time[2]!);
  }
}
