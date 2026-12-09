import 'package:flutter/foundation.dart';

class AppHealthService {
  static final AppHealthService instance = AppHealthService._();
  AppHealthService._();

  final Map<String, int> _totals = {};
  final Map<String, int> _violations = {};
  final List<String> _events = [];
  static const int _maxEvents = 300;

  DateTime Function() clock = DateTime.now;
  int pendingAcks = 0;

  Map<String, int> get totals => Map.unmodifiable(_totals);
  Map<String, int> get violations => Map.unmodifiable(_violations);
  List<String> get events => List.unmodifiable(_events);

  void count(String key, [int delta = 1]) {
    _totals[key] = (_totals[key] ?? 0) + delta;
  }

  bool check(String rule, bool ok, {int? value}) {
    if (ok) return true;
    _violations[rule] = (_violations[rule] ?? 0) + 1;
    count('verif_$rule');
    record('verification_failed rule=$rule${value != null ? ' value=$value' : ''} total=${_violations[rule]}');
    return false;
  }

  void record(String stage, {Object? error}) {
    final now = clock().toUtc().toIso8601String();
    final errStr = error != null ? ' [${error.runtimeType}]' : '';
    final entry = '$now $stage$errStr';
    _events.add(entry);
    if (_events.length > _maxEvents) {
      _events.removeAt(0);
    }
    if (kDebugMode) {
      debugPrint('🧭 [Health] $entry');
    }
  }

  Map<String, int> summary({Map<String, int>? totals, Map<String, int>? violations}) {
    final t = totals ?? _totals;
    final v = violations ?? _violations;
    return {
      'enviadas': t['entrega_enviada'] ?? 0,
      'confirmadas': t['entrega_confirmada'] ?? 0,
      'sem_confirmacao': t['entrega_sem_confirmacao'] ?? 0,
      'desistencias': t['entrega_desistiu'] ?? 0,
      'perdidas_ao_receber': t.entries.where((e) => e.key.startsWith('msg_rx_perdida')).fold(0, (a, e) => a + e.value),
      'verificacoes_que_falharam': v.values.fold(0, (a, n) => a + n),
    };
  }

  String buildReport({Map<String, int>? totals, Map<String, int>? violations, List<String>? lines, int? pending, DateTime? now}) {
    final t = totals ?? _totals;
    final v = violations ?? _violations;
    final l = lines ?? _events;
    final p = pending ?? pendingAcks;
    final b = StringBuffer()
      ..writeln('NullPeer: health report')
      ..writeln('Generated at ${(now ?? clock()).toUtc().toIso8601String()}')
      ..writeln('(no messages, names, accounts, keys or addresses)')
      ..writeln()
      ..writeln('Summary');
    summary(totals: t, violations: v).forEach((k, n) => b.writeln('  $k: $n'));
    b
      ..writeln('  pending_acks_now: $p')
      ..writeln();
    if (v.isNotEmpty) {
      b.writeln('Failed checks');
      v.forEach((k, n) => b.writeln('  $k: $n'));
      b.writeln();
    }
    b.writeln('Counts since app opened');
    for (final k in (t.keys.toList()..sort())) {
      b.writeln('  $k: ${t[k]}');
    }
    b
      ..writeln()
      ..writeln('Recent events (${l.length > 120 ? 120 : l.length})');
    for (final line in (l.length > 120 ? l.sublist(l.length - 120) : l)) {
      b.writeln('  $line');
    }
    return b.toString();
  }

  static int duplicates(Iterable<String?> ids) {
    final seen = <String>{};
    var n = 0;
    for (final id in ids) {
      if (id == null || id.isEmpty) continue;
      if (!seen.add(id)) n++;
    }
    return n;
  }

  void resetForTest() {
    _totals.clear();
    _violations.clear();
    _events.clear();
    pendingAcks = 0;
    clock = DateTime.now;
  }
}
