typedef RouteStat = ({String id, String type, Map<dynamic, dynamic> values});

bool? relayedRoute(Iterable<RouteStat> stats) {
  final byId = {for (final stat in stats) stat.id: stat};
  RouteStat? pair;
  for (final stat in stats) {
    if (stat.type != 'transport') continue;
    pair = byId[stat.values['selectedCandidatePairId']];
    if (pair != null) break;
  }
  pair ??= stats.where((stat) => stat.type == 'candidate-pair' && stat.values['nominated'] == true && stat.values['state'] == 'succeeded').firstOrNull;
  if (pair == null) return null;
  final ends = [byId[pair.values['localCandidateId']], byId[pair.values['remoteCandidateId']]].nonNulls;
  if (ends.isEmpty) return null;
  return ends.any((end) => end.values['candidateType'] == 'relay');
}
