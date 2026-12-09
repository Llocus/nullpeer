import 'package:intl/intl.dart';

import '../../../core/i18n/translations.dart';

class ChatTime {
  ChatTime._();

  static String get _locale => switch (I18n.instance.current) {
    'pt' => 'pt_BR',
    'es' => 'es_ES',
    _ => 'en_US',
  };

  static final _formats = <String, DateFormat>{};

  static DateFormat _format(String pattern, DateFormat Function(String locale) create) {
    final locale = _locale;
    return _formats.putIfAbsent('$pattern|$locale', () => create(locale));
  }

  static String clock(int millis) => _format('Hm', DateFormat.Hm).format(DateTime.fromMillisecondsSinceEpoch(millis));

  static String listLabel(int millis) {
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (day == today) return clock(millis);
    if (day == today.subtract(const Duration(days: 1))) return tx(en: 'Yesterday', pt: 'Ontem', es: 'Ayer');
    return date.year == now.year ? _format('MMMd', DateFormat.MMMd).format(date) : _format('yMMMd', DateFormat.yMMMd).format(date);
  }

  static String dateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (day == today) return tx(en: 'Today', pt: 'Hoje', es: 'Hoy');
    if (day == today.subtract(const Duration(days: 1))) return tx(en: 'Yesterday', pt: 'Ontem', es: 'Ayer');
    final month = _format('MMM', DateFormat.MMM).format(date).replaceAll('.', '');
    final year = date.year != now.year ? ' ${date.year}' : '';
    return tx(en: '$month ${date.day}$year', pt: '${date.day} de $month$year', es: '${date.day} de $month$year');
  }

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}
