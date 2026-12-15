class CandidateFilter {
  static const maxHost = 6;
  static const maxReflexive = 2;
  static const maxRelay = 4;

  final _seen = <String>{};
  final _hosts = <String>[];
  var _reflexive = 0;
  var _relay = 0;

  static List<String>? _parts(String candidate) {
    final parts = candidate.trim().replaceFirst('a=', '').split(RegExp(r'\s+'));
    if (parts.length < 8 || !parts[0].startsWith('candidate:') || parts[6] != 'typ') return null;
    return parts;
  }

  static int _rank(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    final octets = address.split('.');
    if (octets.length == 4) {
      final first = int.tryParse(octets[0]) ?? 0;
      final second = int.tryParse(octets[1]) ?? 0;
      if (first == 100 && second >= 64 && second < 128) return 3;
      if (first == 172 && second >= 16 && second < 32) return 4;
      return 2;
    }
    if (address.endsWith('.local')) return 0;
    return 5;
  }

  List<String> select(Iterable<String> candidates, {String Function(String item)? text}) {
    final read = text ?? (item) => item;
    final items = candidates.toList();
    final order = List<int>.generate(items.length, (index) => index);
    int rankOf(int index) {
      final parts = _parts(read(items[index]));
      return parts == null || parts[7] != 'host' ? -1 : _rank(parts[4].toLowerCase());
    }

    order.sort((a, b) {
      final byRank = rankOf(a).compareTo(rankOf(b));
      return byRank != 0 ? byRank : a.compareTo(b);
    });
    return [
      for (final index in order)
        if (_keep(read(items[index]))) items[index],
    ];
  }

  bool _keep(String candidate) {
    final parts = _parts(candidate);
    if (parts == null) return true;
    final protocol = parts[2].toLowerCase();
    final address = parts[4].toLowerCase();
    final type = parts[7];
    if (address.startsWith('fe80:')) return false;
    if (!_seen.add('$type|$protocol|$address')) return false;
    switch (type) {
      case 'host':
        if (protocol != 'udp' || _hosts.length >= maxHost) return false;
        _hosts.add(address);
        return true;
      case 'srflx' || 'prflx':
        if (protocol != 'udp' || _reflexive >= maxReflexive) return false;
        _reflexive++;
        return true;
      case 'relay':
        if (_relay >= maxRelay) return false;
        _relay++;
        return true;
    }
    return true;
  }

  static String sdp(String description) {
    final lines = description.split('\r\n');
    final candidates = [
      for (final line in lines)
        if (line.startsWith('a=candidate:')) line,
    ];
    if (candidates.isEmpty) return description;
    final kept = CandidateFilter().select(candidates).toSet();
    return [
      for (final line in lines)
        if (!line.startsWith('a=candidate:') || kept.contains(line)) line,
    ].join('\r\n');
  }
}
