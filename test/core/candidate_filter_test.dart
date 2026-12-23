import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/realtime/candidate_filter.dart';

String candidate(String address, String type, {String protocol = 'udp', int port = 50000, int priority = 2122260223, String base = '0.0.0.0'}) =>
    'candidate:1 1 $protocol $priority $address $port typ $type${type == 'host' ? '' : ' raddr $base rport 0'} generation 0';

void main() {
  final bridges = [for (var second = 17; second < 31; second++) '172.$second.0.1'];

  test('a computer full of virtual networks still offers its real addresses', () {
    final kept = CandidateFilter().select([
      for (final address in [...bridges, '100.89.235.60', '10.8.0.1', 'fd00::1', '2804:14c::1', 'fe80::1', '192.168.3.9']) ...[
        candidate(address, 'host'),
        candidate(address, 'host', protocol: 'tcp', port: 9),
      ],
    ]);
    expect(kept.first, contains('192.168.3.9'));
    expect(kept[1], contains('2804:14c::1'));
    expect(kept.where((line) => line.contains(' 172.') || line.contains('100.89') || line.contains('fd00')), hasLength(CandidateFilter.maxVirtual));
    expect(kept.where((line) => line.contains(' tcp ') || line.contains('fe80')), isEmpty);
  });

  test('public IPv6 finds room even when virtual networks arrive first', () {
    final filter = CandidateFilter()..select([for (final address in bridges) candidate(address, 'host')]);
    expect(filter.select([candidate('2804:14c::1', 'host')]), hasLength(1));
    expect(filter.select([candidate('192.168.3.9', 'host')]), hasLength(1));
  });

  test('the public address seen from the real network survives next to the one of a VPN', () {
    final filter = CandidateFilter();
    final early = filter.select([candidate('203.0.113.7', 'srflx', port: 1, base: '10.8.0.1'), candidate('203.0.113.7', 'srflx', port: 2, base: '172.17.0.1')]);
    expect(early, hasLength(CandidateFilter.maxVirtualReflexive));
    final late = filter.select([candidate('203.0.113.7', 'srflx', port: 3, base: '192.168.3.9')]);
    expect(late, hasLength(1));
  });

  test('relays are capped and the fastest ones go first', () {
    final kept = CandidateFilter().select([for (var port = 1; port < 40; port++) candidate('198.51.100.1', 'relay', port: port, priority: port)]);
    expect(kept, hasLength(CandidateFilter.maxRelay));
    expect(kept.first, contains(' 39 198.51.100.1 39 '));
  });

  test('session descriptions keep their other lines and lose the noise', () {
    final filtered = CandidateFilter.sdp(
      [
        'v=0',
        'm=application 9 UDP/DTLS/SCTP webrtc-datachannel',
        for (final address in [...bridges, '192.168.3.9']) 'a=${candidate(address, 'host')}',
        'a=${candidate('203.0.113.7', 'srflx')}',
        'a=sctp-port:5000',
      ].join('\r\n'),
    );
    expect(filtered, contains('192.168.3.9'));
    expect(filtered, contains('203.0.113.7'));
    expect(filtered, contains('a=sctp-port:5000'));
    expect('a=candidate'.allMatches(filtered).length, CandidateFilter.maxVirtual + 2);
  });
}
