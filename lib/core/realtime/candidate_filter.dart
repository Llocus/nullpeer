enum _Network { lan, publicV6, virtual }

class CandidateFilter {
  static const maxLan = 4;
  static const maxPublicV6 = 3;
  static const maxVirtual = 2;
  static const maxHost = maxLan + maxPublicV6 + maxVirtual;
  static const maxReflexive = 3;
  static const maxVirtualReflexive = 1;
  static const maxRelay = 4;

  final _seen = <String>{};
  final _hosts = <_Network, int>{};
  final _reflexive = <bool, int>{};
  var _relay = 0;

  static List<String>? _parts(String candidate) {
    final parts = candidate.trim().replaceFirst('a=', '').split(RegExp(r'\s+'));
    if (parts.length < 8 || !parts[0].startsWith('candidate:') || parts[6] != 'typ') return null;
    return parts;
  }

  static _Network _network(String address) {
    if (address.contains(':')) {
      final first = int.tryParse(address.split(':').first, radix: 16) ?? 0;
      return first >= 0x2000 && first < 0x4000 ? _Network.publicV6 : _Network.virtual;
    }
    final octets = address.split('.');
    if (octets.length != 4) return _Network.lan;
    final first = int.tryParse(octets[0]) ?? 0;
    final second = int.tryParse(octets[1]) ?? 0;
    if (first == 100 && second >= 64 && second < 128) return _Network.virtual;
    if (first == 172 && second >= 16 && second < 32) return _Network.virtual;
    return _Network.lan;
  }

  static int _rank(String address) => switch (_network(address)) {
    _Network.publicV6 => 1,
    _Network.lan => address.startsWith('10.') ? 2 : 0,
    _Network.virtual => address.startsWith('100.') ? 3 : 4,
  };

  static String _base(List<String> parts) {
    final at = parts.indexOf('raddr');
    return at < 0 || at + 1 >= parts.length ? '' : parts[at + 1].toLowerCase();
  }

  static int _order(List<String>? parts) {
    if (parts == null) return -1;
    return switch (parts[7]) {
      'host' => _rank(parts[4].toLowerCase()),
      'srflx' || 'prflx' => _rank(_base(parts)),
      _ => 0,
    };
  }

  static int _priority(List<String>? parts) => parts == null ? 0 : int.tryParse(parts[3]) ?? 0;

  List<String> select(Iterable<String> candidates, {String Function(String item)? text}) {
    final read = text ?? (item) => item;
    final items = candidates.toList();
    final parsed = [for (final item in items) _parts(read(item))];
    final order = List<int>.generate(items.length, (index) => index)
      ..sort((a, b) {
        final byOrder = _order(parsed[a]).compareTo(_order(parsed[b]));
        if (byOrder != 0) return byOrder;
        final byPriority = _priority(parsed[b]).compareTo(_priority(parsed[a]));
        return byPriority != 0 ? byPriority : a.compareTo(b);
      });
    return [
      for (final index in order)
        if (_keep(parsed[index])) items[index],
    ];
  }

  bool _keep(List<String>? parts) {
    if (parts == null) return true;
    final protocol = parts[2].toLowerCase();
    final address = parts[4].toLowerCase();
    final type = parts[7];
    if (address.startsWith('fe80:')) return false;
    switch (type) {
      case 'host':
        final network = _network(address);
        final limit = switch (network) {
          _Network.lan => maxLan,
          _Network.publicV6 => maxPublicV6,
          _Network.virtual => maxVirtual,
        };
        final used = _hosts[network] ?? 0;
        if (protocol != 'udp' || used >= limit || !_seen.add('host|$address')) return false;
        _hosts[network] = used + 1;
        return true;
      case 'srflx' || 'prflx':
        final virtual = _rank(_base(parts)) >= 2;
        final used = _reflexive[virtual] ?? 0;
        if (protocol != 'udp' || used >= (virtual ? maxVirtualReflexive : maxReflexive) || !_seen.add('$type|$address|${parts[5]}')) return false;
        _reflexive[virtual] = used + 1;
        return true;
      case 'relay':
        if (_relay >= maxRelay || !_seen.add('relay|$protocol|$address|${parts[5]}')) return false;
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
