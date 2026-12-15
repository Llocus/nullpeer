import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/realtime/candidate_filter.dart';

String candidate(String address, String type, {String protocol = 'udp', int port = 50000}) =>
    'candidate:1 1 $protocol 2122260223 $address $port typ $type${type == 'host' ? '' : ' raddr 0.0.0.0 rport 0'} generation 0';

void main() {
  final bridges = [for (var second = 17; second < 31; second++) '172.$second.0.1'];

  test('a computer full of virtual networks still offers its real address first', () {
    final gathered = [
      for (final address in [...bridges, '192.168.3.9', '100.89.235.60', '10.8.0.1', 'fe80::1']) ...[
        candidate(address, 'host'),
        candidate(address, 'host', protocol: 'tcp', port: 9),
      ],
    ];
    final kept = CandidateFilter().select(gathered);
    expect(kept.first, contains('192.168.3.9'));
    expect(kept, hasLength(CandidateFilter.maxHost));
    expect(kept.where((line) => line.contains(' tcp ') || line.contains('fe80')), isEmpty);
  });

  test('reflexive and relay addresses always find room in later batches', () {
    final filter = CandidateFilter();
    filter.select([for (final address in bridges) candidate(address, 'host')]);
    final later = filter.select([
      for (var port = 1; port < 40; port++) candidate('203.0.113.7', 'srflx', port: port),
      for (var port = 1; port < 40; port++) candidate('198.51.100.$port', 'relay', port: port),
    ]);
    expect(later.where((line) => line.contains('srflx')), hasLength(1));
    expect(later.where((line) => line.contains('relay')), hasLength(CandidateFilter.maxRelay));
  });

  test('session descriptions keep their other lines and lose the noise', () {
    final sdp = [
      'v=0',
      'm=application 9 UDP/DTLS/SCTP webrtc-datachannel',
      for (final address in [...bridges, '192.168.3.9']) 'a=${candidate(address, 'host')}',
      'a=${candidate('203.0.113.7', 'srflx')}',
      'a=sctp-port:5000',
    ].join('\r\n');
    final filtered = CandidateFilter.sdp(sdp);
    expect(filtered, contains('192.168.3.9'));
    expect(filtered, contains('203.0.113.7'));
    expect(filtered, contains('a=sctp-port:5000'));
    expect('a=candidate'.allMatches(filtered).length, CandidateFilter.maxHost + 1);
  });
}
