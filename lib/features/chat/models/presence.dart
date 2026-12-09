import 'package:flutter/material.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';

enum PresenceStatus {
  online,
  away,
  busy,
  invisible,
  offline;

  static const selectable = [online, away, busy, invisible];

  String get wire => name;

  static PresenceStatus fromWire(String? value) => PresenceStatus.values.asNameMap()[value?.trim().toLowerCase()] ?? offline;

  bool get isReachable => this != offline && this != invisible;

  Color get color => switch (this) {
    online => AppColors.neonGreen,
    away => AppColors.statusAway,
    busy => AppColors.neonRed,
    invisible || offline => AppColors.textSecondary,
  };

  IconData? get symbol => switch (this) {
    online => Icons.check_rounded,
    away => Icons.schedule_rounded,
    busy => Icons.remove_rounded,
    invisible || offline => null,
  };

  String get label => switch (this) {
    online => tx(en: 'Available', pt: 'Disponível', es: 'Disponible'),
    away => tx(en: 'Away', pt: 'Ausente', es: 'Ausente'),
    busy => tx(en: 'Busy', pt: 'Ocupado', es: 'Ocupado'),
    invisible => tx(en: 'Invisible', pt: 'Invisível', es: 'Invisible'),
    offline => tx(en: 'Offline', pt: 'Offline', es: 'Desconectado'),
  };
}
