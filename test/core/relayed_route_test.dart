import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/core/realtime/relayed_route.dart';

void main() {
  List<RouteStat> stats({String local = 'host', String remote = 'srflx', bool transport = true}) => [
    if (transport) (id: 'T', type: 'transport', values: {'selectedCandidatePairId': 'P'}),
    (id: 'other', type: 'candidate-pair', values: {'localCandidateId': 'R', 'remoteCandidateId': 'R', 'state': 'succeeded', 'nominated': false}),
    (id: 'P', type: 'candidate-pair', values: {'localCandidateId': 'L', 'remoteCandidateId': 'M', 'state': 'succeeded', 'nominated': true}),
    (id: 'L', type: 'local-candidate', values: {'candidateType': local}),
    (id: 'M', type: 'remote-candidate', values: {'candidateType': remote}),
    (id: 'R', type: 'local-candidate', values: {'candidateType': 'relay'}),
  ];

  test('only the pair in use decides whether the link is relayed', () {
    expect(relayedRoute(stats()), isFalse);
    expect(relayedRoute(stats(local: 'relay')), isTrue);
    expect(relayedRoute(stats(remote: 'relay')), isTrue);
    expect(relayedRoute(stats(transport: false)), isFalse);
    expect(relayedRoute(const []), isNull);
  });
}
